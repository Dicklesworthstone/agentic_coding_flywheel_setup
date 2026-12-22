// Regenerate the /cloud-agents share artwork after editing its card data in
// lib/social-image-routes.ts or the shared template in lib/social-image.tsx.
// The images are bundled as data so those routes need no filesystem access or
// external fetch. This writes image data only, not application source code.
import { randomUUID } from "node:crypto";
import { renameSync, writeFileSync } from "node:fs";
import sharp from "sharp";
import { renderSocialImage } from "../lib/social-image.tsx";
import { getStaticRouteSocialData } from "../lib/social-image-routes.ts";

const data = getStaticRouteSocialData("/cloud-agents");
const images = {};
for (const [variant, height] of [["opengraph", 630], ["twitter", 600]]) {
  const response = await renderSocialImage(data, variant);
  const bytes = Buffer.from(await response.arrayBuffer());
  const image = await sharp(bytes).metadata();
  if (response.status !== 200 || bytes.length <= 40_000 ||
      image.format !== "jpeg" || image.width !== 1200 || image.height !== height) {
    throw new Error(`Invalid ${variant} artwork; existing image data was not changed`);
  }
  images[variant] = bytes.toString("base64");
}
// Prepare both variants and the complete file before replacing existing data.
const destination = new URL("../lib/cloud-social-images.json", import.meta.url);
const temporary = new URL(`./cloud-social-images-${randomUUID()}.json`, destination);
writeFileSync(temporary, JSON.stringify(images) + "\n", { flag: "wx" });
renameSync(temporary, destination);
console.log("Rendered both cloud share-image assets (1200×630 and 1200×600)");
