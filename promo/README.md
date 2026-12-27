# The promotional film

One minute, 1920×1080, 60 frames a second. Every bar, widget, menu, notification and desktop in it is a real config in
[gallery](gallery), drawn by `bloodshell shot`: nothing is a mock-up. The film itself is a program for
[bloodshot](https://github.com/anomalyco/bloodshot).

| | |
| --- | --- |
| `gallery` | 18 bars, 29 widgets, 14 notifications, 10 menus and 9 desktops, and the editor with its live reload. |
| `art.py` | Paints the wallpapers, covers and faces of the gallery, in `gallery/img`. |
| `plates.py` | Has bloodshell draw the gallery: stills, and movies with transparency. |
| `film/assets.py` | The grounds, the grid of desktops, the letters made of blood, and the size of each plate. |
| `film/src` | The film: `scenes` is what happens on each beat, `liquid` the shader of the blood. |
| `film/sound.py` | The effects, on the same beats, mixed with the song. |

## To make it again

With `bloodshell`, `ffmpeg` and Python with numpy, scipy and pillow. `SHOT` is a clone of bloodshot, and `ANTON` the
file of the [Anton](https://fonts.google.com/specimen/Anton) typeface.

```sh
python3 promo/art.py
python3 promo/plates.py promo/plates
python3 promo/film/assets.py promo/plates "$ANTON"
python3 promo/film/sound.py song.mp3 promo/plates/mix.wav

cp -r promo/film/src "$SHOT/src/examples/flagship/promo"
mkdir -p "$SHOT/target" && ln -sfn "$PWD/promo/plates" "$SHOT/target/bloodshell"
cd "$SHOT" && ./scripts/bloodshot build promo && ./target/promo -o promo.mp4 --no-verify
```

`--no-verify` because the checks of bloodshot take the cuts and the words of the background for mistakes.

## What is not ours

- The song: "Vengeance Electro", by Of Far Different Nature.
  [CC0](https://opengameart.org/content/vengeance-electro), so it can be used without credit.
- The typefaces Anton and JetBrains Mono, both under the Open Font License.

The numbers on screen are those of the [README](../README.md) and [the benchmarks](../bench).
