#!/bin/sh
# Every icon and logo from brand/emblem.png (no text) and brand/logo.png (with text). Run from client/.
set -eu

# Square around the emblem's ring, measured by fitting a circle to it: centre (626, 614), radius 506.
# Centring on the emblem's edges would be off, as its stars stick out further at the top.
ring=1205x1205+24+12
background='#080A0E'
android=src-tauri/gen/android/app/src/main/res
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

magick brand/emblem.png -crop "$ring" +repage -resize 1024x1024 \
	\( -size 1024x1024 xc:black -fill white -draw 'roundrectangle 0,0 1023,1023 180,180' \) \
	-alpha off -compose CopyOpacity -composite "PNG32:$work/icon.png"
npx tauri icon "$work/icon.png"
rm -rf src-tauri/icons/ios

# Android masks the icon to a circle of two thirds of the layer, so the ring goes inside that. The
# emblem fades out at the edge, into the background colour behind the layer.
magick brand/emblem.png -crop "$ring" +repage \
	\( -size 1205x1205 xc:black -fill white -draw 'circle 602,602 602,8' -blur 0x10 \) \
	-alpha off -compose CopyOpacity -composite "PNG32:$work/layer.png"

layer() {
	for folder in "$android" src-tauri/icons/android; do
		magick "$work/layer.png" -filter Lanczos -resize "$(($2 * 2 / 3))x$(($2 * 2 / 3))" \
			-background none -gravity center -extent "$2x$2" \
			"PNG32:$folder/mipmap-$1/ic_launcher_foreground.png"
	done
}
layer mdpi 108
layer hdpi 162
layer xhdpi 216
# Far more than these densities ask for, as the launch screen shows this layer much larger.
layer xxhdpi 1080
layer xxxhdpi 1080

for colours in "$android/values" src-tauri/icons/android/values; do
	sed -i "s/\(name=\"ic_launcher_background\">\)[^<]*/\1$background/" "$colours/ic_launcher_background.xml"
done

magick brand/emblem.png -crop "$ring" +repage -resize 64x64 -strip static/favicon.png
# In the sizes it is shown at, as WebKit scales images down coarsely.
for size in 48 80 160 240; do
	magick brand/logo.png -filter Lanczos -resize "${size}x$size" -unsharp 0x0.6 -strip "static/logo-$size.png"
done
