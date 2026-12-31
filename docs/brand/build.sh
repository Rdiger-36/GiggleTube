#!/bin/sh
# Draws the banners and the preview picture of the repository into docs/images. Needs rsvg-convert (librsvg).
set -eu
cd "$(dirname "$0")/../images"

# Prints the picture. Arguments: width, height, scale of the logo, background, text color, tagline color.
draw() {
  cat <<SVG
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $1 $2" width="$1" height="$2" font-family="'Helvetica Neue', Helvetica, Arial, sans-serif">
  <rect width="$1" height="$2" fill="$4"/>
  <g transform="translate($(($1 / 2 + 30)) $(($2 / 2))) scale($3)">
    <rect x="-478" y="-83" width="136" height="166" rx="66" fill="none" stroke="#f2293a" stroke-width="23"/>
    <path d="M-428 -29 V29 L-379 0 Z" fill="$5" stroke="$5" stroke-width="10" stroke-linejoin="round"/>
    <text x="-272" y="32" font-size="150" font-weight="700" letter-spacing="-3" fill="$5">Y<tspan dx="7">T</tspan> <tspan fill="#f2293a">Zero</tspan></text>
    <text x="-268" y="88" font-size="37" font-weight="500" fill="$6">Your YT Zero server, native on your devices</text>
  </g>
</svg>
SVG
}

draw 1600 400 1 '#1e1e1e' '#f0f0f0' '#a0a0a0' | rsvg-convert -w 3200 -o banner-dark.png
draw 1600 400 1 '#ffffff' '#1e1e1e' '#666666' | rsvg-convert -w 3200 -o banner-light.png
draw 1280 640 1 '#1e1e1e' '#f0f0f0' '#a0a0a0' | rsvg-convert -w 2560 -o social-preview.png
