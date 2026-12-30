# Flocon ❄️

**Il neige sur le bureau de l'ordinateur.** La neige se pose sur les vraies fenêtres, on joue avec, et un chat s'y promène.

Application native pour **macOS** (Swift) et **Windows** (C#), sans moteur de jeu externe. Elle est en vente depuis novembre 2026 : **[www.flocon.be](https://www.flocon.be)**

![Flocon sur macOS : le chat marche sur une fenêtre enneigée, la neige est posée sur le Dock](docs/mac-chat.png)

## Ce que fait l'app

- La neige tombe derrière les fenêtres et s'accumule sur leur bord, sur le Dock ou au-dessus de la barre des tâches.
- Une fenêtre fermée ou rétrécie laisse tomber sa neige ; secouée, elle la projette.
- Le curseur balaie la neige. En maintenant le clic, on roule une boule ; trois boules empilées font un bonhomme.
- Un chasse-neige dégage le sol.
- Un chat suit le curseur, saute de fenêtre en fenêtre, s'endort et se laisse caresser.

| Bonhomme de neige (Windows) | Le chat ronronne (Windows) |
|---|---|
| ![Un bonhomme de neige à écharpe rouge posé sur la barre des tâches](docs/windows-bonhomme.png) | ![Le chat bleu nuit, les yeux fermés, avec des cœurs](docs/windows-chat.png) |

## Les techniques utilisées

| | macOS | Windows |
|---|---|---|
| Langage | Swift | C# (.NET Framework 4.8) |
| Interface | AppKit, SwiftUI | WinForms |
| Dessin | SpriteKit | rendu logiciel (GDI+ et accès direct aux pixels) dans des fenêtres transparentes |
| Position des fenêtres | CGWindowList et fonctions privées de macOS | API Win32 et DWM |
| Code | [mac/main.swift](mac/main.swift), [mac/chat.swift](mac/chat.swift) | [windows/Flocon.cs](windows/Flocon.cs), [windows/Chat.cs](windows/Chat.cs) |

Le site ([site/index.html](site/index.html)) est une page HTML, CSS et JavaScript sans framework, en français et en anglais.

## Quelques problèmes résolus

- **Coller la neige aux fenêtres qu'on déplace.** Sur Mac, un fil d'exécution dédié relève la position des fenêtres en mouvement et déplace la neige avec elles, sans attendre l'image suivante. Voir [mac/main.swift](mac/main.swift).
- **Laisser passer les clics.** L'app couvre tout l'écran, mais n'intercepte la souris que sur la neige, une boule ou le chat.
- **Un chat aux mouvements fluides.** Il est animé pièce par pièce (corps, pattes, tête, queue) et non image par image. Ses sauts sont des paraboles calculées pour atterrir sur leur cible, même quand des fenêtres s'ouvrent ou se ferment sous lui.
- **Se remettre d'une panne du système.** Il arrive, rarement, que macOS ne relance pas l'affichage d'un calque après une pause. L'app surveille ses calques et remplace celui qui se fige.

## Les tests

Deux scénarios [GitHub Actions](.github/workflows), démarrés à la main, essaient l'app complète sur des machines de GitHub : macOS 15 et 26 (puce Apple et Intel), Windows Server 2022 et 2025.

- Ils ouvrent, déplacent et ferment des fenêtres. Sur Windows, ils pilotent aussi la souris pour construire un bonhomme.
- Ils prennent des captures d'écran à chaque étape ; les images de cette page en viennent.
- Sur Mac, la position du chat est relevée à chaque image pour détecter le moindre à-coup ([mac/tests/chat.py](mac/tests/chat.py)).
- L'option `--selftest` vérifie les calculs internes : découpe de la neige, sauts du chat, licence.

## Compiler

**Mac** (macOS 15 ou plus, outils de développement Xcode) :

```sh
mac/build.sh && open mac/Flocon.app
```

**Windows** (SDK .NET) :

```sh
dotnet build windows/Flocon.csproj -c Release -o out
```

Au premier lancement, l'app demande une clé de licence ; le bouton « Tester la neige » permet de l'essayer 30 secondes.

## Limites connues

- La neige tombe sur l'écran principal seulement.
- L'app n'est pas signée par un compte développeur payant : macOS et Windows affichent un avertissement à la première ouverture.

## À propos

Projet personnel de Yessen Hedir : idée, choix de design, essais sur Mac et PC, vente et support client.

Le code est publié pour être lu. Tous droits réservés.
