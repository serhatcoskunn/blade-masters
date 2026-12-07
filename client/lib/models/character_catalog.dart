import 'package:flutter/material.dart';

/// Playable character looks. Purely cosmetic: every character moves and
/// fights the same, only the headgear / outfit changes. The body keeps the
/// team palette (you blue, enemies their own colours) so players stay easy
/// to tell apart. Keep the ids in sync with server/src/shared/CharacterCatalog.ts.
class CharacterSpec {
  final String id;
  final String name;

  /// Short flavour line for the shop card.
  final String tagline;
  final int price;

  /// Accent colour used for the shop tile and name.
  final Color accent;

  const CharacterSpec({
    required this.id,
    required this.name,
    required this.tagline,
    required this.price,
    required this.accent,
  });
}

const String kDefaultCharacterId = 'knight';

const List<CharacterSpec> kCharacterCatalog = [
  CharacterSpec(
    id: 'knight',
    name: 'Şövalye',
    tagline: 'Miğferi sağlam, gözü pek',
    price: 0,
    accent: Color(0xFF38BDF8),
  ),
  CharacterSpec(
    id: 'ninja',
    name: 'Ninja',
    tagline: 'Gölgelerin efendisi',
    price: 200,
    accent: Color(0xFF94A3B8),
  ),
  CharacterSpec(
    id: 'pirate',
    name: 'Korsan',
    tagline: 'Tek gözle de nişan alır',
    price: 250,
    accent: Color(0xFFEF4444),
  ),
  CharacterSpec(
    id: 'viking',
    name: 'Viking',
    tagline: 'Boynuzlu miğfer, gür sakal',
    price: 300,
    accent: Color(0xFFF59E0B),
  ),
  CharacterSpec(
    id: 'janissary',
    name: 'Yeniçeri',
    tagline: 'Börkü başında, bıyığı burma',
    price: 350,
    accent: Color(0xFFF8FAFC),
  ),
  CharacterSpec(
    id: 'sultan',
    name: 'Sultan',
    tagline: 'Sorguç takar, tokat atar',
    price: 500,
    accent: Color(0xFFFACC15),
  ),
];

CharacterSpec getCharacterById(String id) {
  return kCharacterCatalog.firstWhere(
    (c) => c.id == id,
    orElse: () => kCharacterCatalog[0],
  );
}
