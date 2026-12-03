import { ACTIVE_FROM } from './growthRepository.js';
import {
  DEFAULT_SENDER,
  GOALS,
  type FoundPlace,
  type GoalProgress,
  type OutreachStore,
  type Persona,
  type PersonaInput,
  type PersonaStatus,
  type Place,
  type PlaceKind,
  type PlaceSource,
  type PlaceStatus,
  type Sender,
} from './outreachPorts.js';
import { AuroraRepository } from './repository.js';
import { cleanSender } from './strategist.js';

const list = (v: unknown) =>
  String(v ?? '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
const joined = (items: string[]) =>
  items
    .map((s) => s.replace(/\s*,\s*/g, ' ').trim())
    .filter(Boolean)
    .join(', ');

const PERSONA_COLUMNS = `p.id::text, p.name, p.age_band, p.gender, p.interests, p.description, p.why, p.keywords,
       p.status, p.created_at::text,
       (SELECT count(*) FROM outreach_places o WHERE o.persona_id = p.id) AS places,
       (SELECT count(*) FROM outreach_places o WHERE o.persona_id = p.id
          AND o.status IN ('contacted', 'replied', 'joined', 'declined')) AS contacted,
       (SELECT count(*) FROM link_clicks c JOIN link_codes l ON l.code = c.code WHERE l.persona_id = p.id) AS clicks,
       (SELECT count(*) FROM signup_sources s JOIN link_codes l ON l.code = s.code WHERE l.persona_id = p.id) AS signups,
       (SELECT count(*) FROM signup_sources s JOIN link_codes l ON l.code = s.code JOIN users u ON u.id = s.user_id
          WHERE l.persona_id = p.id AND ${ACTIVE_FROM('7')}) AS active7`;

const persona = (r: Record<string, unknown>): Persona => ({
  id: r.id as string,
  name: r.name as string,
  ageBand: r.age_band as string,
  gender: r.gender as Persona['gender'],
  interests: list(r.interests),
  description: r.description as string,
  why: r.why as string,
  keywords: list(r.keywords),
  status: r.status as PersonaStatus,
  createdAt: r.created_at as string,
  places: Number(r.places),
  contacted: Number(r.contacted),
  clicks: Number(r.clicks),
  signups: Number(r.signups),
  active7: Number(r.active7),
});

const PLACE_COLUMNS = `o.id::text, o.persona_id::text, o.kind, o.name, o.url, o.audience, o.audience_size, o.note, o.source,
       o.verified, o.status, o.draft, o.link_code, o.contacted_at::text, o.created_at::text,
       (SELECT count(*) FROM link_clicks c WHERE c.code = o.link_code) AS clicks,
       (SELECT count(*) FROM signup_sources s WHERE s.code = o.link_code) AS signups`;

const place = (r: Record<string, unknown>): Place => ({
  id: r.id as string,
  personaId: r.persona_id as string,
  kind: r.kind as PlaceKind,
  name: r.name as string,
  url: r.url as string,
  audience: r.audience as string,
  audienceSize: r.audience_size === null || r.audience_size === undefined ? null : Number(r.audience_size),
  note: r.note as string,
  source: r.source as PlaceSource,
  verified: Boolean(r.verified),
  status: r.status as PlaceStatus,
  draft: r.draft as string,
  linkCode: (r.link_code as string | null) ?? null,
  contactedAt: (r.contacted_at as string | null) ?? null,
  createdAt: r.created_at as string,
  clicks: Number(r.clicks),
  signups: Number(r.signups),
});

export class AuroraOutreachRepository extends AuroraRepository implements OutreachStore {
  async goals(): Promise<GoalProgress> {
    const [counts] = await this.query(
      `SELECT (SELECT count(*) FROM users) AS users,
              (SELECT count(*) FROM users WHERE created_at > now() - interval '14 days') AS signups14,
              (SELECT count(DISTINCT who) FROM (
                 SELECT author_id AS who FROM posts WHERE created_at > now() - interval '7 days' AND status <> 'deleted'
                 UNION ALL SELECT user_id FROM empathies WHERE created_at > now() - interval '7 days') x) AS active7`,
    );
    // The moment the Nth person joined, for each goal already reached.
    const reached = await Promise.all(
      GOALS.map(async (n) => {
        const [r] = await this.query(
          `SELECT created_at::text AS at FROM users ORDER BY created_at, id OFFSET :o LIMIT 1`,
          { o: n - 1 },
        );
        return (r?.at as string | undefined) ?? null;
      }),
    );
    return {
      users: Number(counts?.users ?? 0),
      active7: Number(counts?.active7 ?? 0),
      signups14: Number(counts?.signups14 ?? 0),
      reached,
    };
  }

  async personas(statuses: PersonaStatus[]): Promise<Persona[]> {
    const rows = await this.query(
      `SELECT ${PERSONA_COLUMNS} FROM personas p
       WHERE p.status = ANY (string_to_array(:st, ','))
       ORDER BY CASE p.status WHEN 'active' THEN 0 WHEN 'suggested' THEN 1 ELSE 2 END, p.created_at DESC
       LIMIT 100`,
      { st: statuses.join(',') },
    );
    return rows.map(persona);
  }

  async persona(id: string): Promise<Persona | null> {
    const [r] = await this.query(`SELECT ${PERSONA_COLUMNS} FROM personas p WHERE p.id = :id::uuid`, { id });
    return r ? persona(r) : null;
  }

  async personaNames(): Promise<string[]> {
    const rows = await this.query(`SELECT name FROM personas ORDER BY created_at DESC LIMIT 100`);
    return rows.map((r) => r.name as string);
  }

  async addPersonas(adminId: string, items: PersonaInput[], status: PersonaStatus): Promise<string[]> {
    const ids: string[] = [];
    for (const p of items) {
      const [r] = await this.query(
        `WITH made AS (
           INSERT INTO personas (name, age_band, gender, interests, description, why, keywords, status)
           VALUES (:name, :age, :gender, :interests, :description, :why, :keywords, :status)
           RETURNING id
         ), logged AS (
           INSERT INTO admin_actions (admin_id, action, target_id, note)
           SELECT :admin::uuid, 'persona_add', id, :name FROM made
         )
         SELECT id::text FROM made`,
        {
          admin: adminId,
          name: p.name,
          age: p.ageBand,
          gender: p.gender,
          interests: joined(p.interests),
          description: p.description,
          why: p.why,
          keywords: joined(p.keywords),
          status,
        },
      );
      if (r) ids.push(r.id as string);
    }
    return ids;
  }

  async updatePersona(
    adminId: string,
    id: string,
    p: Partial<PersonaInput> & { status?: PersonaStatus },
  ): Promise<boolean> {
    const rows = await this.query(
      `WITH done AS (
         UPDATE personas SET
           name = coalesce(CAST(:name AS text), name),
           age_band = coalesce(CAST(:age AS text), age_band),
           gender = coalesce(CAST(:gender AS text), gender),
           interests = coalesce(CAST(:interests AS text), interests),
           description = coalesce(CAST(:description AS text), description),
           why = coalesce(CAST(:why AS text), why),
           keywords = coalesce(CAST(:keywords AS text), keywords),
           status = coalesce(CAST(:status AS text), status),
           updated_at = now()
         WHERE id = :id::uuid
         RETURNING id, name, status
       ), logged AS (
         INSERT INTO admin_actions (admin_id, action, target_id, note)
         SELECT :admin::uuid, 'persona_' || status, id, name FROM done
       )
       SELECT id::text FROM done`,
      {
        admin: adminId,
        id,
        name: p.name ?? null,
        age: p.ageBand ?? null,
        gender: p.gender ?? null,
        interests: p.interests ? joined(p.interests) : null,
        description: p.description ?? null,
        why: p.why ?? null,
        keywords: p.keywords ? joined(p.keywords) : null,
        status: p.status ?? null,
      },
    );
    return rows.length > 0;
  }

  async places(personaId: string): Promise<Place[]> {
    const rows = await this.query(
      `SELECT ${PLACE_COLUMNS} FROM outreach_places o WHERE o.persona_id = :p::uuid
       ORDER BY CASE o.status WHEN 'skipped' THEN 2 WHEN 'declined' THEN 2 ELSE 0 END,
                o.verified DESC, o.audience_size DESC NULLS LAST, o.created_at
       LIMIT 300`,
      { p: personaId },
    );
    return rows.map(place);
  }

  async place(id: string): Promise<Place | null> {
    const [r] = await this.query(`SELECT ${PLACE_COLUMNS} FROM outreach_places o WHERE o.id = :id::uuid`, { id });
    return r ? place(r) : null;
  }

  async addPlaces(personaId: string, items: FoundPlace[]): Promise<number> {
    let added = 0;
    for (const p of items) {
      const rows = await this.query(
        `INSERT INTO outreach_places (persona_id, kind, name, url, audience, audience_size, note, source, verified)
         SELECT :persona::uuid, :kind, :name, :url, :audience, CAST(:size AS bigint), :note, :source, :verified
         WHERE EXISTS (SELECT 1 FROM personas WHERE id = :persona::uuid)
         ON CONFLICT (persona_id, kind, lower(name)) DO UPDATE SET
           -- A search with real numbers confirms a guess made earlier.
           url = CASE WHEN EXCLUDED.verified AND NOT outreach_places.verified THEN EXCLUDED.url ELSE outreach_places.url END,
           audience = CASE WHEN EXCLUDED.verified THEN EXCLUDED.audience ELSE outreach_places.audience END,
           audience_size = CASE WHEN EXCLUDED.verified THEN EXCLUDED.audience_size ELSE outreach_places.audience_size END,
           verified = outreach_places.verified OR EXCLUDED.verified
         RETURNING (xmax = 0) AS fresh`,
        {
          persona: personaId,
          kind: p.kind,
          name: p.name,
          url: p.url,
          audience: p.audience,
          size: p.audienceSize,
          note: p.note,
          source: p.source,
          verified: p.verified,
        },
      );
      if (rows[0]?.fresh) added++;
    }
    return added;
  }

  async updatePlace(
    adminId: string,
    id: string,
    p: { status?: PlaceStatus; draft?: string; note?: string },
  ): Promise<boolean> {
    const rows = await this.query(
      `WITH done AS (
         UPDATE outreach_places SET
           status = coalesce(CAST(:status AS text), status),
           draft = coalesce(CAST(:draft AS text), draft),
           note = coalesce(CAST(:note AS text), note),
           contacted_at = CASE WHEN CAST(:status AS text) = 'contacted' THEN coalesce(contacted_at, now()) ELSE contacted_at END
         WHERE id = :id::uuid
         RETURNING id, status, name
       ), logged AS (
         INSERT INTO admin_actions (admin_id, action, target_id, note)
         SELECT :admin::uuid, 'place_' || status, id, name FROM done WHERE CAST(:status AS text) IS NOT NULL
       )
       SELECT id::text FROM done`,
      { admin: adminId, id, status: p.status ?? null, draft: p.draft ?? null, note: p.note ?? null },
    );
    return rows.length > 0;
  }

  async saveDraft(id: string, draft: string, linkCode: string, label: string, channel: string): Promise<string> {
    // The place keeps the first link code it was given, so a link already
    // shared keeps counting.
    const [r] = await this.query(
      `WITH target AS (SELECT id, persona_id, link_code FROM outreach_places WHERE id = :id::uuid),
       code AS (
         INSERT INTO link_codes (code, channel, label, persona_id)
         SELECT :code, :channel, :label, persona_id FROM target WHERE link_code IS NULL
         RETURNING code
       )
       UPDATE outreach_places o SET
         draft = :draft,
         link_code = coalesce(o.link_code, (SELECT code FROM code)),
         status = CASE WHEN o.status = 'new' THEN 'drafted' ELSE o.status END
       FROM target WHERE o.id = target.id
       RETURNING o.link_code`,
      { id, draft, code: linkCode, label: label.slice(0, 80), channel },
    );
    if (!r) throw new Error('place not found');
    return r.link_code as string;
  }

  async sender(): Promise<Sender | null> {
    const [r] = await this.query(`SELECT value::text FROM promo_settings WHERE key = 'outreach_sender'`);
    if (!r) return DEFAULT_SENDER;
    try {
      return cleanSender(JSON.parse(r.value as string) as Record<string, unknown>) ?? DEFAULT_SENDER;
    } catch {
      return DEFAULT_SENDER;
    }
  }

  async saveSender(adminId: string, s: Sender): Promise<void> {
    await this.query(
      `INSERT INTO promo_settings (key, value, updated_by, updated_at)
       VALUES ('outreach_sender', CAST(:v AS jsonb), :admin::uuid, now())
       ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by, updated_at = now()`,
      { admin: adminId, v: JSON.stringify(s) },
    );
  }
}
