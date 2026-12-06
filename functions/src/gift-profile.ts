import type {DocumentData} from "firebase-admin/firestore";

const noteFields = ["likes", "preferences", "ideas", "wishlist", "avoid"] as const;
const legacyNotes = ["likes", "preferences", "ideas"] as const;
const profileFields = ["about", "hobbies", "colors", "clothing", "pants", "shoeSize", "avatar", "age"] as const;
const avatars = ["cherry", "gold", "green", "blue", "gift", "leaf", "star", "heart"];
const shoeSystems = ["MX", "US", "EU", "UK", "cm"];

function text(value: unknown, limit = 500): value is string {
  return typeof value === "string" && value.trim().length > 0 && [...value].length <= limit;
}

export function discloseGiftProfile(
  profile: DocumentData | undefined,
  specific: DocumentData | undefined,
  includeProfile: boolean,
  dependent?: {age?: number},
) {
  const shared: unknown[] = Array.isArray(profile?.shared) ? profile.shared : [];
  const specificShared: readonly unknown[] = Array.isArray(specific?.shared) ? specific.shared :
    specific && Object.hasOwn(specific, "shared") ? [] : legacyNotes;
  const values: Record<string, unknown> = profile?.values ?? {};
  const notes: Record<string, string> = {};

  for (const key of noteFields) {
    // A private or deliberately blank override also blocks fallback.
    if (specific && Object.hasOwn(specific, key)) {
      if (specificShared.includes(key) && text(specific[key])) notes[key] = specific[key];
    } else if (key !== "preferences" && shared.includes(key) && text(values[key])) {
      notes[key] = values[key];
    }
  }

  const sharedProfile: Record<string, unknown> = {};
  if (includeProfile) {
    for (const key of profileFields) {
      if (!shared.includes(key)) continue;
      const value = key === "age" && dependent ? dependent.age : values[key];
      if (key === "age") {
        if (typeof value === "number" && Number.isInteger(value) && value >= 0 && value <= 120) {
          sharedProfile.age = value;
        }
      } else if (key === "avatar") {
        if (typeof value === "string" && avatars.includes(value)) sharedProfile.avatar = value;
        if (value === "google") sharedProfile.avatar = "cherry";
      } else if (key === "shoeSize") {
        if (text(value, 16) && value.length && typeof values.shoeSystem === "string" &&
            shoeSystems.includes(values.shoeSystem)) {
          sharedProfile.shoeSize = value;
          sharedProfile.shoeSystem = values.shoeSystem;
        }
      } else if (key === "colors") {
        if (text(value, 47) && /^#[0-9A-F]{6}(,#[0-9A-F]{6}){0,5}$/.test(value)) {
          sharedProfile.colors = value;
        }
      } else if (text(value, key === "clothing" || key === "pants" ? 32 : 500) && value.length) {
        sharedProfile[key] = value;
      }
    }
  }

  return {
    notes: Object.keys(notes).length ? {likes: "", preferences: "", ideas: "", ...notes} : null,
    ...(Object.keys(sharedProfile).length && {profile: sharedProfile}),
  };
}
