#!/usr/bin/env bash
# Stage a complete per-year installation for both WiX and manual installs.
# R27 is native .NET 10. Earlier years use the CLR selected by Revit at startup.
set -euo pipefail

year="${1:?usage: installer/stage.sh <2025|2026|2027> [configuration]}"
case "$year" in
  2025) tfm=net8.0-windows;  suffix=R25 ;;
  2026) tfm=net8.0-windows;  suffix=R26 ;;
  2027) tfm=net10.0-windows; suffix=R27 ;;
  *) echo "stage.sh: unsupported Revit year '$year'" >&2; exit 2 ;;
esac
config="${2:-Release $suffix}"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$root/src/GanttIt.Revit/bin/$config/$tfm"
dest="$root/installer/stage/$year"

if [[ ! -f "$out/GanttIt.Revit.dll" || ! -f "$out/GanttIt.addin" ]]; then
  echo "stage.sh: no build output in '$out' — build \"$config\" first" >&2
  exit 1
fi

rm -rf "$dest"
app="$dest/GanttIt"
mkdir -p "$app"
copy_build() {
  local source="$1" target="$2"
  mkdir -p "$target"
  cp -r "$source/." "$target/"
  rm "$target/GanttIt.addin"
  for dll in "$target"/*.dll; do rm -f "${dll%.dll}.xml"; done
}

if [[ "$year" == 2027 ]]; then
  cp "$out/GanttIt.addin" "$dest/"
  copy_build "$out" "$app"
else
  # The API package version stays tied to the Revit year on both builds.
  flags=(-c "$config" --nologo "-p:GanttItVersion=${GANTTIT_VERSION:-}")
  dotnet build "$root/installer/smart/Loader.csproj" "${flags[@]}"
  dotnet build "$root/src/GanttIt.Revit/GanttIt.Revit.csproj" "${flags[@]}" -p:RevitTargetFramework=net10.0-windows
  cp "$root/installer/smart/bin/$config/net8.0-windows/GanttIt.Loader.dll" "$app/"
  copy_build "$out" "$app/net8"
  copy_build "$root/src/GanttIt.Revit/bin/$config/net10.0-windows" "$app/net10"
  sed -e 's/GanttIt\.Revit\.dll/GanttIt.Loader.dll/g' \
      -e 's/GanttIt\.Revit\.App/DesignsOS.Revit.RuntimeLoader/g' "$out/GanttIt.addin" > "$dest/GanttIt.addin"
  grep -Fq 'GanttIt.Loader.dll</Assembly>' "$dest/GanttIt.addin"
  grep -Fq 'DesignsOS.Revit.RuntimeLoader</FullClassName>' "$dest/GanttIt.addin"
fi

echo "staged $config -> installer/stage/$year"
(cd "$dest" && find . -type f | sort)
