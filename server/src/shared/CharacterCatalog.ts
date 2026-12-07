/**
 * Cosmetic character looks a player can pick. They do not change gameplay;
 * the server only validates the id and passes it on to every client.
 * Keep in sync with client/lib/models/character_catalog.dart.
 */
export const CHARACTER_IDS = ['knight', 'ninja', 'pirate', 'viking', 'janissary', 'sultan'] as const;
export type CharacterId = (typeof CHARACTER_IDS)[number];
export const DEFAULT_CHARACTER: CharacterId = 'knight';

export function validCharacter(id: unknown): CharacterId {
  return (CHARACTER_IDS as readonly string[]).includes(id as string) ? (id as CharacterId) : DEFAULT_CHARACTER;
}
