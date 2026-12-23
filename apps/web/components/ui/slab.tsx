import type { CSSProperties } from "react";
import { cn } from "@/lib/utils";
import styles from "./slab.module.css";

const INK = [8, 10, 32];
/** Thin enough that the slab's edges read as smooth. */
const LAYERS = 30;

/** A few characters cut from a solid slab, in one colour. Decoration: say the same thing in text nearby. */
export function Slab({ children, rgb, className }: { children: string; rgb: string; className?: string }) {
  const colour = rgb.split(", ").map(Number);
  return (
    <div
      aria-hidden="true"
      className={cn(styles.slab, "select-none", className)}
      style={{ "--slab": rgb, "--characters": children.length } as CSSProperties}
    >
      <div>
        {Array.from({ length: LAYERS }, (_, layer) => {
          // Each slice further back is a little darker.
          const light = 0.68 - (layer / LAYERS) * 0.5;
          const shade = colour.map((value, i) => Math.round(INK[i] + (value - INK[i]) * light));
          return (
            <span
              key={layer}
              style={{ "--i": layer, color: layer ? `rgb(${shade.join(" ")})` : undefined } as CSSProperties}
            >
              {children}
            </span>
          );
        })}
      </div>
    </div>
  );
}
