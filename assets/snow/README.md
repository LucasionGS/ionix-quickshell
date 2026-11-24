# Snowflakes

Sources of `ionix/components/snow/*.png`, the flakes `components/Snowfall.qml` draws. The shell
ships the PNGs because QtQuick.Particles asks Qt SVG for a buffer it refuses ("The requested
buffer size is too big") on every load. Re-render after changing one:

```sh
for f in soft crystal; do
  rsvg-convert -w 64 -h 64 assets/snow/flake-$f.svg -o ionix/components/snow/flake-$f.png
done
```
