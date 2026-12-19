# Заря (Zarya) Engine

A lighting engine for Roblox, written in Luau.

Zarya means "dawn" in Russian. The goal is to get lighting into Roblox that the default engine can't do, while still running in real games and not just in Studio.

> Very early. Right now it's mostly the foundation (math, color, sampling, blur, parallel helpers). Nothing is usable in a game yet.

## Planned

- **Baked global illumination** using radiosity + raytracing, rendered into EditableImages
- **Area lights**, point lights and lights with real size (soft shadows)
- **Custom materials** with albedo, normal and specular maps
- **Procedural sky and fog**
- **Parallel Luau** with interlacing so it doesn't kill your frame rate

## Project structure

```
src/
  client/          client scripts
  server/          server scripts
  shared/Zarya/
    Lighting/      baked gi, lightmaps
    Materials/     albedo, normal, specular
    Sky/           sky and fog
    Util/          math, color, sampling, blur, parallel stuff
```

## Running it

You need [Rokit](https://github.com/rojo-rbx/rokit) and the Rojo plugin in Studio.

```bash
rokit install
rojo serve
```

Then open Studio, click Connect in the Rojo plugin and the engine shows up in `ReplicatedStorage.Shared.Zarya`.

## Contributing

Issues and pull requests are welcome, especially if you know your way around rendering or Parallel Luau.
