// All positions are milliseconds except timed comments, which use seconds.
export function resumePosition(position: number, duration: number): number {
  return Number.isFinite(position) && position >= 5000 && position < duration - 5000 ? position : 0;
}

export function retryQuality(current: number, available: number[]): number {
  const tiers: number[] = [80, 64, 32, 16];
  for (const tier of tiers) {
    if (tier < current && (available.length === 0 || available.includes(tier))) {
      return tier;
    }
  }
  return current;
}

export interface TimedComment {
  time: number;
}

export function commentIndex(items: TimedComment[], seconds: number): number {
  let low: number = 0;
  let high: number = items.length;
  while (low < high) {
    const mid: number = Math.floor((low + high) / 2);
    if (items[mid].time < seconds) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}
