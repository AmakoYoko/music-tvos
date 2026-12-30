# Installer Music sur l'Apple TV (une seule fois, au Mac)

Le Mac doit avoir Xcode connecté au compte Apple (le même que pour Music iOS et Video), et `brew install xcodegen jq`.

1. **Code** : `git clone https://github.com/AmakoYoko/music-tvos.git ~/music-tvos` (dépôt public, copie de `tvos/` du dépôt Music, poussée par `git subtree split -P tvos`).
2. **Apple TV appairée avec le Mac** (déjà fait pour Video) : sinon Apple TV › Réglages › Télécommandes et appareils ›
   Télécommande et appareils, puis Xcode › Window › Devices and Simulators › Pair.
3. **Réglages** : `cd ~/music-tvos/renew && cp renew.env.example renew.env`, puis remplir `TEAM_ID` (celui de Music iOS)
   et `DEVICE_ID` (`xcrun devicectl list devices`, le même que pour Video).
4. **Première installation** : `~/music-tvos/renew/renew.sh --force` (2 à 4 minutes).
5. **Renouvellement automatique** (tous les 4 jours, 5 h 30 et 14 h 30) :
   `cp ~/music-tvos/renew/one.lamas.musictv-renew.plist ~/Library/LaunchAgents/ && launchctl load ~/Library/LaunchAgents/one.lamas.musictv-renew.plist`

Journal : `~/Library/Application Support/lamas-musictv-renew/last.log`. Un échec arrive sur Chime (sujet `music`).
Le compte gratuit limite à 3 applis par appareil : Video + Music sur l'Apple TV, ça passe.
