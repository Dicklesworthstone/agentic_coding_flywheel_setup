import { createSocialImage } from "@/lib/social-image";
import { getStaticRouteSocialData, socialImageAlt } from "@/lib/social-image-routes";

// /presentation is a static document (public/presentation/index.html, served by
// the rewrite in next.config.ts), so there is no page for Next to add these
// cards to: its <head> names this route and opengraph-image by hand.
const data = getStaticRouteSocialData("/presentation");

export const alt = socialImageAlt(data);
export const size = { width: 1200, height: 600 };
export const contentType = "image/jpeg";
// Share card design 3: see SOCIAL_CARD_DESIGN in lib/social-image.tsx.
// This card's URL is versioned by hand: after a visible change to it, raise
// the ?v= on both image URLs in public/presentation/index.html.

export default function Image() {
  return createSocialImage(data, "twitter");
}
