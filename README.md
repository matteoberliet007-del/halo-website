# Halo

Site de téléchargement de Halo pour macOS.

## Publier une version

1. Vérifier la version dans `Halo.app/Contents/Info.plist` et valider l’archive ZIP sur Mac.
2. Ajouter le ZIP sous `downloads/Halo-<version>-Mac.zip`.
3. Dans `index.html`, mettre à jour le lien de téléchargement et le numéro affiché. Publier l’archive et la page dans le même commit sur `main`.
4. Vérifier depuis le site public que le bouton télécharge la bonne version.

Pour les mises à jour intégrées à Halo, publier aussi le flux Sparkle signé sous `updates/appcast.xml` après avoir vérifié que toutes les archives référencées sont disponibles. Conserver les archives qui figurent encore dans le flux.
