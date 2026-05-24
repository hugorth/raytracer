# RayTracer

Prototype macOS natif en C++/Objective-C++ avec rendu temps reel sur GPU via Metal.

## Ce que fait l'application

- Ray tracing temps reel avec reflexions de lumières
- Spheres, boxes et plans editables comme on veut
- Lumiere point ou directionnelle
- Deplacement fluide de l'objet selectionne au clavier
- Interface native AppKit sobre

## Build

```bash
cmake -S . -B build
cmake --build build -j 8
```

## Lancer

```bash
open build/RayTracingAtelier.app
```

Ou directement :

```bash
build/RayTracingAtelier.app/Contents/MacOS/RayTracingAtelier
```

## Controles

- Glisser dans la vue : orbiter la camera
- Molette : zoom
- `ZQSD` ou `WASD` : deplacer l'objet selectionne
- `E` : monter l'objet
- `X` : descendre l'objet

## Structure

- `src/main.mm` : fenetre, interface et interactions
- `src/Scene.*` : scene editable et logique C++
- `src/Renderer.*` : pont Metal et upload des donnees GPU
- `shaders/RayTracer.metal` : kernel de ray tracing
