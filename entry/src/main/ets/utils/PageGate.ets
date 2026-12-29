/** One request per scroll. Layout, spring rebound and network completion cannot rearm it. */
export class PageGate {
  private scrolling: boolean = false;
  private pulling: boolean = false;

  start(busy: boolean): void {
    this.scrolling = !busy;
    this.pulling = false;
  }

  pull(busy: boolean): void {
    this.scrolling = false;
    this.pulling = !busy;
  }

  take(refresh: boolean = false): boolean {
    const allowed = refresh ? this.pulling : this.scrolling;
    this.scrolling = false;
    this.pulling = false;
    return allowed;
  }
}
