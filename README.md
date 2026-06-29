# The Trampolin Block 🦘

> A Minetest / Luanti mod that adds a physics-based **Trampolin Block** — every player, mob, object, and even TNT that falls on it gets launched back into the air with realistic air-pressure bounce physics.

---

## ✨ Features

| Feature | Details |
|---|---|
| **Realistic air-pressure physics** | Bounce height ≈ drop height, dampened by ~18% per bounce (like real air resistance) |
| **Affects everything** | Players, mobs (via Lua entities), dropped items, TNT, minecarts — anything with velocity |
| **Energy conservation** | The harder you fall, the higher you fly. Minimum velocity keeps small hops snappy |
| **Particle effects** | Spring-dust particles burst from the surface on contact |
| **Sound feedback** | Volume scales with impact speed (`trampolin_bounce` sound event) |
| **Cooldown system** | Prevents double-triggering within 400 ms for smooth repeated bounces |
| **Chat command** | `/trampolin` places a block directly beneath your feet for quick testing |

---

## 🎮 Physics Formula

The mod uses an **energy-conservation + damping** model:

```
bounce_velocity = |fall_velocity| × BOUNCE_FACTOR
```

| Constant | Default | Description |
|---|---|---|
| `BOUNCE_FACTOR` | `0.82` | Fraction of kinetic energy kept (1.0 = perfect, 0 = no bounce) |
| `MIN_BOUNCE` | `6.0 m/s` | Minimum upward velocity for small hops |
| `MAX_BOUNCE` | `60.0 m/s` | Safety cap to prevent objects leaving the world |

Horizontal velocity is **preserved**, producing realistic parabolic arcs.

---

## 🔧 Installation

1. **Download** or clone this repository into your Minetest mods folder:
   ```
   ~/.minetest/mods/trampolin_block/
   ```
   or for Luanti:
   ```
   ~/.luanti/mods/trampolin_block/
   ```

2. **Enable** the mod in your world settings (`Configure → Select mods → trampolin_block`).

3. **Launch** your world — the block is ready to use!

---

## 🪵 Crafting

Requires the `default` game (Minetest Game / MTG):

```
[ Steel ] [ Steel ] [ Steel ]
[ Wool  ] [ Wool  ] [ Wool  ]
[ Steel ] [ Steel ] [ Steel ]
```

An alternative recipe using **slimeballs** (if `mobs` or `mobs_mc` is installed) is registered automatically.

---

## 🎨 Textures

| File | Description |
|---|---|
| `textures/trampolin_block_top.png` | Electric-blue jumping mat with spring frame and bounce-arrow logo |
| `textures/trampolin_block_side.png` | Dark steel frame with rivets and vertical support struts |

---

## 💬 Chat Commands

| Command | Privilege | Description |
|---|---|---|
| `/trampolin` | `interact` | Place a Trampolin Block directly beneath your feet |

---

## ⚙️ Configuration (source)

You can tweak physics constants directly at the top of [`init.lua`](init.lua):

```lua
local BOUNCE_FACTOR = 0.82   -- energy kept per bounce (0–1)
local MIN_BOUNCE    = 6.0    -- minimum upward velocity (m/s)
local MAX_BOUNCE    = 60.0   -- velocity cap (m/s)
local TICK_INTERVAL = 0.05   -- physics check frequency (seconds)
```

---

## 🛠️ Compatibility

| Mod / Game | Status |
|---|---|
| Minetest Game (default) | ✅ Full support (craft recipe, sounds, walk-over) |
| Luanti (standalone) | ✅ Works without `default` |
| `mobs` / `mobs_redo` | ✅ Mobs are launched correctly |
| `mobs_mc` (MineClone2) | ✅ Slimeball craft recipe registered automatically |
| TNT / explosives | ✅ Entities spawned by explosions also bounce |

---

## 📁 File Structure

```
trampolin_block/
├── init.lua          ← Mod logic & bounce physics
├── mod.conf          ← Mod metadata
├── README.md         ← This file
└── textures/
    ├── trampolin_block_top.png   ← Jumping mat (blue, with springs)
    └── trampolin_block_side.png  ← Steel frame sides
```

---

## 📝 License

Code: **MIT License** — free to use, modify, and distribute.  
Textures: **CC BY-SA 4.0** — credit appreciated.

---

## 🙏 Credits

- Concept & code: ronrob-lu  
- Textures: AI-generated (pixel-art style, game-ready)  
- Physics model inspired by real trampoline mechanics and Minetest entity physics

---

*Happy bouncing!* 🕐
