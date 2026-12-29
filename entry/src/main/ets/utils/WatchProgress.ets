import { httpGet } from '../api/CommonApi';
import { getCookieValue } from '../api/CookiesApi';
import { reportWatchProgress } from '../api/HistoryApi';

interface WatchPoint {
  key: string;
  ms: number;
  updated: number;
}

interface HistoryEntry {
  history: HistoryTarget;
  view_at: number;
  progress: number;
}

interface HistoryTarget {
  oid: number;
  cid: number;
}

interface HistoryPage {
  list: HistoryEntry[];
}

const STORAGE_KEY: string = 'WatchPointsV1';
PersistentStorage.persistProp(STORAGE_KEY, '[]');

function readPoints(): WatchPoint[] {
  try {
    const points = JSON.parse(AppStorage.get<string>(STORAGE_KEY) || '[]') as WatchPoint[];
    if (Array.isArray(points)) {
      return points.filter((point: WatchPoint) => point && typeof point.key === 'string' &&
        Number.isFinite(point.ms) && Number.isFinite(point.updated));
    }
  } catch (_) {
    // Ignore malformed data from an interrupted write.
  }
  return [];
}

// Serialize reports so a slow periodic request cannot overwrite the exit position.
let uploads: Promise<void> = Promise.resolve();

export class WatchProgress {
  private aid: number;
  private cid: number;
  private account: string;
  private key: string;
  private lastSecond: number = -1;

  constructor(aid: number, cid: number) {
    this.aid = aid;
    this.cid = cid;
    this.account = getCookieValue('DedeUserID');
    this.key = `${this.account || 'guest'}:${aid}:${cid}`;
  }

  async restore(): Promise<number> {
    const local = readPoints().find((point: WatchPoint) => point.key === this.key);
    const fallback = local ? local.ms : 0;
    if (!this.account || this.aid <= 0) {
      return fallback;
    }
    try {
      const resp = await httpGet('https://api.bilibili.com/x/web-interface/history/cursor?type=archive&ps=20', {
        connectTimeout: 1200, readTimeout: 1500
      });
      if (resp.code === 0 && resp.data) {
        const page = resp.data as HistoryPage;
        const item = page.list.find((row: HistoryEntry) => row.history && row.history.oid === this.aid &&
          row.history.cid === this.cid);
        if (item && Number.isFinite(item.progress) && (!local || item.view_at > local.updated + 2)) {
          return Math.max(0, item.progress * 1000);
        }
      }
    } catch (_) {
      // History is best effort; it must not prevent playback.
    }
    return fallback;
  }

  save(position: number, finished: boolean = false): void {
    if (!Number.isFinite(position) || (!finished && position <= 0)) {
      return;
    }
    const seconds = Math.max(0, Math.floor(position / 1000));
    if (!finished && seconds === this.lastSecond) {
      return;
    }
    this.lastSecond = seconds;
    const points = readPoints().filter((point: WatchPoint) => point.key !== this.key);
    points.unshift({ key: this.key, ms: finished ? 0 : position, updated: Math.floor(Date.now() / 1000) });
    AppStorage.set<string>(STORAGE_KEY, JSON.stringify(points.slice(0, 60)));
    if (this.account && this.aid > 0) {
      uploads = uploads.then(async (): Promise<void> => {
        if (getCookieValue('DedeUserID') === this.account) {
          await reportWatchProgress(this.aid, this.cid, seconds);
        }
      }).catch(() => {});
    }
  }
}
