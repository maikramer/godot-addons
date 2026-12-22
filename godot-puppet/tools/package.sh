#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tools/build.sh
mkdir -p dist
touch dist/.gdignore
temporary="$(mktemp -d .build/pack.XXXXXX)"
trap 'rm -rf -- "$temporary"' EXIT
module="$temporary/godot-puppet"
mkdir -p "$module/addons" "$module/tools"
cp -R addons/godot_puppet "$module/addons/"
cp tools/install.sh "$module/tools/"
cp LICENSE-* "$module/addons/godot_puppet/"
cp .build/godot-cpp/LICENSE.md "$module/addons/godot_puppet/LICENSE-godot-cpp.md"
cat > "$module/INSTALL.txt" <<'TEXT'
Godot Puppet 4.8 • Linux x86-64

Selecione Jolt Physics em Project Settings → Physics → 3D → Physics Engine.
Extraia esta pasta fora do projeto Godot. Feche o editor.
Na pasta godot-puppet, execute

    bash tools/install.sh /caminho/do/projeto

Abra o projeto no Godot e adicione Puppet3D como filho de Skeleton3D.
Use Validar esqueleto no inspetor. Os scripts e a biblioteca estão em
addons/godot_puppet. O instalador também regista a biblioteca antes da
primeira importação para evitar a falha de encerramento no Godot 4.8.
TEXT
archive="$PWD/dist/godot-puppet-4.8-linux-x86_64.zip"
(cd "$temporary" && zip -qr addon.zip godot-puppet)
mv "$temporary/addon.zip" "$archive"
printf '%s\n' "$archive"
