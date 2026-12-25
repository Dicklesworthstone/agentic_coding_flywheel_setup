// framer-motion's spring with a stiffness of 200 and a damping of 25, per millisecond.
const DECAY = 0.0125;
const SWING = Math.sqrt(0.0002 - DECAY * DECAY);

interface GlideOptions {
  /** The value is a percentage, which framer-motion moves over a progress of 0 to 100. */
  percent?: boolean;
  /** Go straight to the target, as framer-motion does with a size under reduced motion. */
  jump?: boolean;
  /** Every new target starts from standstill, as framer-motion does with an SVG attribute the markup gives no value. */
  standstill?: boolean;
  write: (value: number) => void;
}

/**
 * A number that springs after its target the way `<motion.div animate={{ width }}>` does with `{ stiffness: 200, damping: 25 }`,
 * for numbers that get a new target on every frame: no render, no new animation, the same path. It keeps to framer-motion's
 * rules for starting again (the speed is measured over the last frame, time counts in whole milliseconds, a late first frame
 * starts from there), because with a new target every frame those rules are most of what you see.
 */
export class Glide {
  private target = NaN;
  private from: number;
  private startedAt = 0;
  private speed = 0;
  private fresh = false;
  private moving = false;
  private at = NaN;
  private before = NaN;
  private beforeAt = NaN;

  constructor(
    private value: number,
    private options: GlideOptions,
  ) {
    this.from = value;
  }

  aim(target: number, now: number) {
    if (target === this.target) return;
    // The first target comes with the value it starts from.
    if (Number.isNaN(this.at)) this.at = now;
    const passed = Math.min(this.at - this.beforeAt, 30);
    this.speed =
      !this.options.standstill && now - this.at <= 30 && passed > 0
        ? (this.value - this.before) / passed
        : 0;
    this.from = this.value;
    this.target = target;
    this.startedAt = now;
    this.fresh = this.moving = true;
  }

  /** Writes the value for this moment; false once it has arrived. */
  move(now: number) {
    if (!this.moving) return false;
    if (this.fresh && now - this.startedAt > 40) this.startedAt = now;
    this.fresh = false;

    const time = Math.max(0, Math.round(now - this.startedAt));
    const distance = this.options.percent ? 100 : this.target - this.from;
    const swing = (DECAY * distance - this.speed) / SWING;
    const fade = Math.exp(-DECAY * time);
    const sin = Math.sin(SWING * time);
    const cos = Math.cos(SWING * time);
    const left = fade * (swing * sin + distance * cos);
    const speed =
      1000 *
      fade *
      ((DECAY * swing + distance * SWING) * sin + (DECAY * distance - swing * SWING) * cos);

    // framer-motion looks whether it has come to rest every 50 ms, so never sooner than that.
    const fine = Math.abs(distance) < 5;
    if (
      this.options.jump ||
      (time >= 50 && Math.abs(speed) <= (fine ? 0.01 : 2) && Math.abs(left) <= (fine ? 0.005 : 0.5))
    ) {
      this.moving = false;
      this.set(this.target, now);
    } else if (this.options.percent) {
      this.set(this.from + (this.target - this.from) * (1 - left / 100), now);
    } else {
      this.set(this.target - left, now);
    }
    return this.moving;
  }

  private set(value: number, now: number) {
    this.before = this.value;
    this.beforeAt = this.at;
    this.value = value;
    this.at = now;
    this.options.write(value);
  }
}
