# Halo sur Mac

La branche main contient le code dans `.halo/Halo`. Pour compiler sur un Mac Apple Silicon avec Xcode 26, se placer dans `.halo` et exécuter :

```bash
shasum -a 256 -c ci/vendor.sha256
ditto -x -k ci/Sparkle.zip Halo/Vendor
bash Halo/Tests/run-model-tests.sh
bash Halo/build.sh
```

Sparkle 2.10.0 est inclus avec sa licence dans ci/Sparkle.zip. Le résultat est dans outputs/Halo.app.

## Publier

Intégrer les changements sur main avec de nouvelles valeurs pour CFBundleShortVersionString et CFBundleVersion dans Halo/Info.plist. Les deux valeurs doivent augmenter. La modification du plist déclenche Halo dans GitHub Actions. Un lancement manuel sur main est aussi possible. Aucun push provenant d'une pull request externe ne déclenche la signature.

L'étape de compilation ne reçoit aucune clé de signature. Le second job utilise le secret Actions HALO_SPARKLE_KEY pour Sparkle, puis vérifie la clé publique, les deux signatures, l'archive, les versions et l'URL de téléchargement. Les trois fichiers publics sont publiés ensemble. En cas de conflit, relancer le workflow sur la dernière version de main. Une compilation sans secret laisse le site et le flux intacts.

Le secret doit correspondre à la clé publique existante. Ne jamais déposer une clé dans les fichiers ou les journaux. Réserver les droits d'écriture aux personnes de confiance et contrôler les changements de workflow. La signature locale ad hoc de l'app reste distincte de la signature Sparkle. L'app n'est pas notariée.
