# Ask Claude : appli iPhone pour la CMF Watch 3 Pro

Côté iPhone d'un projet personnel : poser une question à Claude depuis la montre (appli montre « Ask Claude », SDK
`cmf-watch-sdk`). Pas de Mac : l'appli est fabriquée par GitHub Actions (IPA non signée) et installée avec SideStore.

État : phase 4, écho montre <-> iPhone par le canal K, sur le lien Bluetooth que Nothing X tient déjà (pas
d'appairage, Nothing X continue de marcher).

- `AskKit/` : `WireKit` (transport, repris tel quel de [fmctools/companion](https://github.com/fmctools/companion),
  MIT, voir `AskKit/Sources/WireKit/LICENSE-companion`) et `AskProto` (protocole « a1 » de l'appli montre, écho).
- `App/` : l'appli SwiftUI. `App/BLELink.swift` est adapté de companion (même licence).
- `.github/workflows/ios.yml` : tests, construction, pré-version avec l'IPA.

Aucune clé ni donnée personnelle dans ce dépôt. Le code repris de companion reste sous licence MIT ; le reste n'est
pas placé sous licence.
