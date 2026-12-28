#!/usr/bin/env bash
# Prépare les fonds animés de Screem. Tout ce qui est dans « fonds » devient une vidéo légère, sans son, avec un aperçu.
#   fonds.sh sortie       écrit les nouveaux fichiers et liste.json dans « sortie »
# sortie/ancienne.json : la liste déjà en ligne. Ce qui n'a pas changé n'est pas refait.
set -euo pipefail
shopt -s nullglob globstar nocaseglob
S=${1:-sortie}; mkdir -p "$S"; [[ -s "$S/ancienne.json" ]] || echo '{"l":[]}' > "$S/ancienne.json"
: > "$S/lignes"
COUPE='scale=480:270:force_original_aspect_ratio=increase,crop=480:270'
ff() { ffmpeg -nostdin -v error -y "$@"; }
# fichier, numéro, genre. Faux dès qu'une étape rate : un fichier abîmé n'arrête pas les autres
preparer() {
  local f=$1 id=$2 x=$3 choix=''
  if [[ $x == webp ]]; then
    ff -i "$f" -frames:v 1 -map_metadata -1 -vf "scale='min(2560,iw)':-2:flags=lanczos" -quality 86 "$S/f-$id.webp" || return 1
  else
    choix='thumbnail=48,'
    ff -i "$f" -t 60 -an -sn -dn -map 0:v:0 -map_metadata -1 -vf "scale='min(2560,trunc(iw/2)*2)':-2:flags=lanczos,format=yuv420p" -fpsmax 60 -c:v libx264 -preset slow -crf 23 -maxrate 14M -bufsize 28M -movflags +faststart "$S/f-$id.mp4" || return 1
    ff -i "$S/f-$id.mp4" -t 4 -an -vf "$COUPE,fps=24" -c:v libx264 -preset slow -crf 30 -movflags +faststart "$S/a-$id.mp4" || return 1
  fi
  ff -i "$S/f-$id.$x" -vf "$choix$COUPE" -frames:v 1 -quality 78 "$S/p-$id.webp" || return 1
  (($(stat -c %s "$S/f-$id.$x") <= 200000000))
}
for f in fonds/**/*.{mp4,mov,mkv,webm,avi,m4v,gif,png,jpg,jpeg,webp}; do
  id=$({ echo v1; cat "$f"; } | sha1sum | cut -c1-12)
  nom=$(basename "$f"); nom=${nom%.*}; nom=$(sed -E 's/[-_]+/ /g; s/ +/ /g; s/^ | $//g' <<< "$nom"); nom=${nom:0:40}; nom=${nom^}
  dos=$(dirname "$f"); dos=${dos#fonds}; dos=${dos#/}; dos=${dos%%/*}; dos=${dos:0:24}
  if jq -e --arg i "$id" '.l[] | select(.id == $i)' "$S/ancienne.json" > /dev/null; then
    jq -c --arg i "$id" --arg n "$nom" --arg g "$dos" 'first(.l[] | select(.id == $i)) | .n = $n | .g = $g' "$S/ancienne.json" >> "$S/lignes"; echo "déjà prêt : $nom"; continue
  fi
  case "${f,,}" in *.png|*.jpg|*.jpeg|*.webp) x=webp ;; *) x=mp4 ;; esac
  if preparer "$f" "$id" "$x"; then
    jq -nc --arg id "$id" --arg n "$nom" --arg g "$dos" --arg x "$x" --argjson t "$(stat -c %s "$S/f-$id.$x")" --arg h "$(sha256sum "$S/f-$id.$x" | cut -d' ' -f1)" '{id: $id, n: $n, g: $g, x: $x, t: $t, h: $h}' >> "$S/lignes"; echo "prêt : $nom"
  else
    rm -f "$S"/?-"$id".*; echo "::warning file=$f::Ce fichier ne se lit pas, il est laissé de côté"
  fi
done
jq -s '{v: 1, l: (unique_by(.id) | sort_by(.g, .n))}' "$S/lignes" > "$S/liste.json"; rm "$S/lignes"
echo "$(jq '.l | length' "$S/liste.json") fonds en tout"
