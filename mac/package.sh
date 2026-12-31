#!/bin/sh
# Prépare les fichiers à vendre (l'app + la notice en français et en anglais) :
#   ../dist/Flocon-Mac-<version>.dmg : fenêtre « glissez Flocon dans Applications »
#   ../dist/Flocon-Mac-<version>.zip : même contenu, pour les liens du mail Brevo
# Usage : ./package.sh
set -e
cd "$(dirname "$0")"
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Flocon.app/Contents/Info.plist)
STAGE="../dist/Flocon $VERSION"
rm -rf "$STAGE" ../dist/Flocon-Mac-*.zip ../dist/Flocon-Mac-*.dmg
mkdir -p "$STAGE"
cp -R Flocon.app "$STAGE/"
cp LISEZ-MOI.txt README.txt "$STAGE/"
# ditto, et non « Compresser » du Finder ni zip : il conserve la signature et les attributs de l'app
ditto -c -k --keepParent "$STAGE" "../dist/Flocon-Mac-$VERSION.zip"

# Image disque : l'app, un raccourci vers Applications et la notice, sur un fond qui montre quoi faire.
# dmgbuild (Python) écrit la mise en page de la fenêtre sans piloter le Finder ; installé une fois dans un dossier à part.
VENV="$HOME/Library/Caches/flocon-dmgbuild"
[ -x "$VENV/bin/dmgbuild" ] || { python3 -m venv "$VENV" && "$VENV/bin/pip" install -q dmgbuild; }
"$VENV/bin/dmgbuild" -s dmg-reglages.py -D stage="$STAGE" Flocon "../dist/Flocon-Mac-$VERSION.dmg" >/dev/null
rm -rf "$STAGE"
echo "Prêt : dist/Flocon-Mac-$VERSION.dmg et dist/Flocon-Mac-$VERSION.zip"
