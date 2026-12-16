/**
 * Interfaces for promo videos: the daily briefs the renderer turns into
 * video, their review score, the admin's decisions, and posting them to
 * Saenggak's own accounts.
 */

/** The scenes in promo/scenes, with the mood each script should match. */
export const TEMPLATES = {
  'dawn-window': 'dawn by a window, a warm mug, the first light: quiet beginnings, small resolutions',
  'rain-window': 'a bus window on a rainy evening, city lights blurred: tiredness, the way home, being kind to oneself',
  'paper-boats': 'paper boats on a calm stream in the morning: letting go, small worries floating away',
  'night-lights': 'rooftops at night, warm lights rising like lanterns: not being alone, others thinking the same',
  'first-snow': 'the first snow in a quiet alley under a streetlamp, one window lit: winter, waiting, small joys, missing someone',
  'desk-lamp': 'a notebook under a desk lamp at night, a pencil writing, a warm mug: writing things down, sorting out the day',
  'dusk-sea': 'the sea at sunset, waves on the sand, birds heading home: ending the day, putting it down, letting it settle',
  'forest-light': 'sunlight through trees on a forest path, dust floating in the light: slowing down, breathing, walking on',
} as const;
export type Template = keyof typeof TEMPLATES;
export const TEMPLATE_NAMES = Object.keys(TEMPLATES) as Template[];

export type VideoStatus = 'brief' | 'rendered' | 'approved' | 'skipped' | 'posted' | 'failed' | 'expired';

export interface VideoScript {
  /** 2 to 4 short lines shown one after another. */
  lines: string[];
  /** The question shown before the closing card. */
  question: string;
  tagline: string;
}

/** What the renderer measured (promo/render.mjs). */
export interface RenderChecks {
  durationS: number;
  width: number;
  height: number;
  hasAudio: boolean;
  bytes: number;
  problems: { kind: string; detail: string }[];
}

export interface VideoReview {
  score: number;
  /** Failed checks that keep a video from going out on its own, whatever the score. */
  blockers: string[];
  parts: Record<string, number>;
  notes: string;
}

export interface Video {
  id: string;
  day: string;
  template: string;
  personaName: string | null;
  script: VideoScript;
  caption: string;
  status: VideoStatus;
  videoKey: string | null;
  posterKey: string | null;
  frameKeys: string[];
  checks: Partial<RenderChecks>;
  score: number | null;
  review: VideoReview | null;
  auto: boolean;
  linkCode: string;
  scheduledFor: string | null;
  posted: Record<string, string>;
  error: string | null;
  createdAt: string;
  clicks: number;
  signups: number;
}

export interface VideoBrief {
  id: string;
  template: string;
  data: VideoScript;
}

export interface AutoSettings {
  enabled: boolean;
  /** 0 to 100: the review score a video needs to go out on its own. */
  threshold: number;
  /** At most this many videos go out on their own a day. */
  perDay: number;
  /** Where approved videos are posted. */
  channels: string[];
}

export const VIDEO_CHANNELS = ['youtube', 'instagram', 'tiktok', 'threads'] as const;
export const DEFAULT_AUTO: AutoSettings = { enabled: false, threshold: 85, perDay: 1, channels: [...VIDEO_CHANNELS] };

export interface VideoDecision {
  approve: boolean;
  caption?: string;
  scheduledFor?: string;
}

export interface VideoStore {
  /** The question for the day: an approved one, else a draft, else null. */
  questionFor(day: string): Promise<string | null>;
  activePersonas(): Promise<{ id: string; name: string; description: string; why: string }[]>;
  videosForDay(day: string): Promise<Video[]>;
  addVideo(v: { day: string; template: string; personaId: string | null; script: VideoScript; caption: string; linkCode: string }): Promise<string>;
  video(id: string): Promise<Video | null>;
  /** Only a brief becomes rendered (or failed). */
  markRendered(id: string, r: { videoKey: string; posterKey: string; frameKeys: string[]; checks: RenderChecks } | { error: string }): Promise<boolean>;
  saveReview(id: string, review: VideoReview): Promise<void>;
  /** Approves a rendered video on its own, if fewer than [perDay] did today. */
  autoApprove(id: string, scheduledFor: string, perDay: number): Promise<boolean>;
  videos(statuses: VideoStatus[], limit: number): Promise<Video[]>;
  decide(id: string, adminId: string, d: VideoDecision & { slot: string }): Promise<boolean>;
  /** Posted by hand, or put back to rendered after a failed post. */
  mark(id: string, adminId: string, status: 'posted' | 'rendered'): Promise<boolean>;
  /**
   * Approved videos whose time has come, taken for this run: their time moves a few
   * minutes ahead, so another run starting meanwhile does not post them a second time.
   */
  dueVideos(limit: number): Promise<Video[]>;
  /** Keeps what one account already took, while the video is still being posted. */
  saveVideoProgress(id: string, posted: Record<string, string>): Promise<void>;
  markVideoPosted(id: string, posted: Record<string, string>, error: string | null): Promise<void>;
  /** Briefs never rendered and rendered videos never decided, older than [days]. */
  expire(days: number): Promise<string[]>;
  autoSettings(): Promise<AutoSettings>;
  saveAutoSettings(adminId: string, s: AutoSettings): Promise<void>;
}

/** Writes the words of a video and its caption. */
export interface ScriptWriter {
  videoScript(input: {
    template: string;
    mood: string;
    question: string | null;
    persona: { name: string; description: string; why: string } | null;
    avoid: string[];
  }): Promise<{ lines: string[]; question: string; caption: string }>;
}

/** Looks at the frames and words of a video and scores it. */
export interface VideoReviewer {
  review(input: { script: VideoScript; caption: string; frames: Uint8Array[] }): Promise<{ parts: Record<string, number>; notes: string }>;
}

/** One of Saenggak's own accounts that takes video. */
export interface VideoPublisher {
  channel: string;
  /** Returns the id of the new post there. [videoUrl] is public. */
  publishVideo(post: { videoUrl: string; caption: string; title: string }): Promise<string>;
}
