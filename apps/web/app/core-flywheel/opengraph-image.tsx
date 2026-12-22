import { createSocialImage } from "@/lib/social-image";
import { getStaticRouteSocialData, socialImageAlt } from "@/lib/social-image-routes";

const data = getStaticRouteSocialData("/core-flywheel");

export const alt = socialImageAlt(data);
export const size = { width: 1200, height: 630 };
export const contentType = "image/jpeg";
// Share card design 3: see SOCIAL_CARD_DESIGN in lib/social-image.tsx.
// Card stats: 12 parts, 7 visualizations, 7 prompts. Update with the counts, so the card's URL changes.

export default function Image() {
  return createSocialImage(data, "opengraph");
}
