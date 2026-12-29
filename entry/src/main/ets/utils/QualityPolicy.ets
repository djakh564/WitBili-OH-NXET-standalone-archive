/** 手表支持的普通画质，不自动选择高帧率、HDR 或超高清流。 */
export function isWatchQn(qn: number): boolean {
  return qn === 16 || qn === 32 || qn === 64 || qn === 80;
}

/** 不依赖服务端的排序；没有满足上限的档位时返回 0，而非升档。 */
export function selectWatchQn(available: number[], ceiling: number): number {
  let selected: number = 0;
  for (const qn of available) {
    if (isWatchQn(qn) && qn <= ceiling && qn > selected) {
      selected = qn;
    }
  }
  return selected;
}
