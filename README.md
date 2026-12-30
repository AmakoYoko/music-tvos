# Music pour Apple TV

Appli tvOS (SwiftUI) de [music.lamas.one](https://music.lamas.one). **Interface pilotée par le serveur** (`src/tv.ts`) :
onglets, rangées et leur ordre viennent de `/api/tv/*`, modifiables dans `data/tv-layout.json` sans réinstaller l'appli
(par défaut : `DEFAULT` dans `src/tv.ts`). L'appli ne contient que les briques d'affichage.

- **Accueil / Bibliothèque** : rangées `home` (accueil YouTube Music), `mpl` (playlists Music), `library:playlists|albums|artists|songs|history` ;
  styles `cards`, `round` (artistes), `songs` (grille de titres). Fiches album, playlist, artiste (`/api/tv/collection`).
- **Recherche** : clavier ou dictée Siri (`/api/tv/search`).
- **En cours** : pochette, fond flouté, paroles synchronisées défilantes (`/api/tv/lyrics/<id>`), file d'attente,
  aléatoire/répétition ; lecture/pause de la télécommande Siri et écran « À l'écoute » de tvOS. « À suivre » automatique (radio).
- **Économiseur de pochettes** : après `screensaver.after` secondes sans toucher la télécommande (180 par défaut, 0 = jamais),
  murs de pochettes de l'historique et des J'aime (`/api/tv/artworks`) ; n'importe quelle touche le ferme.
- **Cast / télécommande** : l'Apple TV est un appareil du canal `/api/live` (kind `tv`), comme la PWA : elle accepte
  `takeover` (transfert de la lecture) et les commandes `do` de la PWA et de l'appli iPhone (bouton *Appareil de sortie*,
  icône TV, dans « En cours » de l'iPhone), et publie son état : l'iPhone devient alors sa télécommande.
  Limite tvOS : une appli tierce ne peut pas être lancée à distance. Music doit être ouverte sur l'Apple TV (ou en arrière-plan
  pendant une lecture) pour apparaître dans la liste.
- **Connexion** : QR code à scanner avec l'iPhone (Lamas ID, page `/tv`), cookie de session conservé.

Code : `Sources/Core` (API, modèles, état, lecteur, Live), `Sources/UI` (composants, écrans, En cours, économiseur).
Icône : `Resources/icon/*.svg`, calques PNG générés avec `rsvg-convert` dans `Resources/Assets.xcassets`.

Installation et renouvellement (compte Apple gratuit, 7 jours) : voir `INSTALL.md`.
