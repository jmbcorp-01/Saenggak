/**
 * Interfaces for the admin's outreach: user-count goals, personas (groups of
 * likely users), the places they gather, and message drafts for each place.
 * Nothing is sent from here: an admin copies a draft and posts it by hand.
 */

export const GOALS = [10, 100, 1_000, 10_000] as const;

export interface GoalProgress {
  /** People with a profile, suspended ones included. */
  users: number;
  /** People who posted or gave 공감 in the last 7 days. */
  active7: number;
  /** Sign-ups in the last 14 days, for the pace. */
  signups14: number;
  /** When each goal was reached, or null. Same order as GOALS. */
  reached: (string | null)[];
}

export type Gender = 'any' | 'female' | 'male';
export type PersonaStatus = 'suggested' | 'active' | 'archived';
export const PERSONA_STATUSES: PersonaStatus[] = ['suggested', 'active', 'archived'];
export const GENDERS: Gender[] = ['any', 'female', 'male'];

export interface PersonaInput {
  name: string;
  ageBand: string;
  gender: Gender;
  interests: string[];
  description: string;
  why: string;
  keywords: string[];
}

export interface Persona extends PersonaInput {
  id: string;
  status: PersonaStatus;
  createdAt: string;
  places: number;
  contacted: number;
  clicks: number;
  signups: number;
  /** Of those, still active a week after joining. */
  active7: number;
}

export type PlaceKind = 'hashtag' | 'youtube' | 'instagram' | 'tiktok' | 'cafe' | 'community' | 'blog' | 'media' | 'other';
export const PLACE_KINDS: PlaceKind[] = ['hashtag', 'youtube', 'instagram', 'tiktok', 'cafe', 'community', 'blog', 'media', 'other'];
export type PlaceSource = 'claude' | 'youtube' | 'naver' | 'admin';
export type PlaceStatus = 'new' | 'drafted' | 'contacted' | 'replied' | 'joined' | 'declined' | 'skipped';
export const PLACE_STATUSES: PlaceStatus[] = ['new', 'drafted', 'contacted', 'replied', 'joined', 'declined', 'skipped'];

/** A place as a finder reports it. */
export interface FoundPlace {
  kind: PlaceKind;
  name: string;
  url: string;
  audience: string;
  audienceSize: number | null;
  note: string;
  source: PlaceSource;
  verified: boolean;
}

export interface Place extends FoundPlace {
  id: string;
  personaId: string;
  status: PlaceStatus;
  draft: string;
  linkCode: string | null;
  contactedAt: string | null;
  createdAt: string;
  clicks: number;
  signups: number;
}

/** The link_codes channel a place's invite link counts under. */
export function channelOf(kind: PlaceKind): string {
  switch (kind) {
    case 'youtube':
      return 'youtube';
    case 'instagram':
    case 'hashtag':
      return 'instagram';
    case 'tiktok':
      return 'tiktok';
    case 'media':
      return 'press';
    case 'other':
      return 'other';
    default:
      return 'community';
  }
}

export interface OutreachStore {
  goals(): Promise<GoalProgress>;
  personas(statuses: PersonaStatus[]): Promise<Persona[]>;
  persona(id: string): Promise<Persona | null>;
  personaNames(): Promise<string[]>;
  addPersonas(adminId: string, items: PersonaInput[], status: PersonaStatus): Promise<string[]>;
  updatePersona(adminId: string, id: string, p: Partial<PersonaInput> & { status?: PersonaStatus }): Promise<boolean>;
  places(personaId: string): Promise<Place[]>;
  place(id: string): Promise<Place | null>;
  /** Adds the ones not already listed for the persona. Returns how many were new. */
  addPlaces(personaId: string, items: FoundPlace[]): Promise<number>;
  updatePlace(adminId: string, id: string, p: { status?: PlaceStatus; draft?: string; note?: string }): Promise<boolean>;
  /** Saves a draft with the place's own link code, made the first time. */
  saveDraft(id: string, draft: string, linkCode: string, label: string, channel: string): Promise<string>;
  /** Who signs outreach messages, or null before it is set. */
  sender(): Promise<Sender | null>;
  saveSender(adminId: string, s: Sender): Promise<void>;
}

/**
 * Who signs outreach messages: a real person at a real company, with an
 * address that takes replies. Set once on the console; the code adds it to
 * every draft, so Claude never writes or changes it.
 */
export interface Sender {
  name: string;
  role: string;
  company: string;
  email: string;
}

/** Who signs until someone sets another sender on the console. */
export const DEFAULT_SENDER: Sender = { name: '서진호', role: '대표', company: 'JMB Corporation', email: 'support@saenggak.app' };

/** What a channel actually has, read from its platform when we can, so a draft can name it. */
export interface ChannelFacts {
  title: string;
  description: string;
  /** Newest first. */
  recentVideos: string[];
}

/** Claude's draft for one place: a title (email subject or board post title) and the body. */
export interface OutreachText {
  subject: string;
  message: string;
}

/** Claude's side: groups of likely users, where they are, and what to say. */
export interface Strategist {
  personas(count: number, avoid: string[]): Promise<PersonaInput[]>;
  places(persona: PersonaInput): Promise<FoundPlace[]>;
  /**
   * A message for one place; {link} marks where the invite link goes. Facts
   * about the channel, when known, are the only specifics it may mention.
   */
  outreach(persona: PersonaInput, place: FoundPlace, extra?: { facts?: ChannelFacts | null; sender?: Sender | null }): Promise<OutreachText>;
}

/** A search API that finds real places for a keyword. */
export interface PlaceFinder {
  source: PlaceSource;
  find(keyword: string): Promise<FoundPlace[]>;
}
