// Step 4 (LibreSprite): make the background colour transparent.
//
//   libresprite -b <in.png> --script 4_libresprite_key.js --sheet <out.png>
//
// In batch mode --save-as does not see the script's edits, but --sheet does,
// so a one-frame sheet is how the keyed image is written.
//
// The background is whatever colour the top-left pixel has: Pyxel's grey key
// and TIC-80's colour 0 both sit there, and no sprite touches that corner.
const col = app.pixelColor
// Batch mode has no editor, so there is no activeImage: go through the sprite.
const sprite = app.activeSprite
const img = sprite.layer(0).cel(0).image
const key = img.getPixel(0, 0)
let cleared = 0
for (let y = 0; y < img.height; ++y) {
  for (let x = 0; x < img.width; ++x) {
    const c = img.getPixel(x, y)
    if (col.rgbaR(c) === col.rgbaR(key) && col.rgbaG(c) === col.rgbaG(key) && col.rgbaB(c) === col.rgbaB(key)) {
      img.putPixel(x, y, col.rgba(0, 0, 0, 0))
      cleared++
    }
  }
}
console.log("libresprite: keyed " + cleared + " background pixels to transparent")
