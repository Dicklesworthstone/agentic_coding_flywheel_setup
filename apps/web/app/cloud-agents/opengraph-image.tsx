import { createSocialImage } from "@/lib/social-image";
import { getStaticRouteSocialData, socialImageAlt } from "@/lib/social-image-routes";

// Served from the pre-rendered images in lib/cloud-social-images.json.
const data = getStaticRouteSocialData("/cloud-agents");

export const alt = socialImageAlt(data);
export const size = { width: 1200, height: 630 };
export const contentType = "image/jpeg";
// Share card design 3: see SOCIAL_CARD_DESIGN in lib/social-image.tsx.

export default function Image() {
  return createSocialImage(data, "opengraph");
}
