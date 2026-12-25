# Pokémon Añil · R36S

![Pokémon Añil · Dani](pokemon-anil.webp)

**[Descargar pokemon-anil-r36s.zip](https://github.com/Riosporteador124/pokemon-anil-r36s/releases/download/r36s-2026-12-23/pokemon-anil-r36s.zip)** · [Releases](https://github.com/Riosporteador124/pokemon-anil-r36s/releases) · [SHA-256](SHA256SUMS.txt)

> **Antes de empezar** · Guarda una copia del fangame en tu PC. Tras verificar la preparación, la consola elimina los archivos de instalación usados en gamedata. Conserva userdata para mantener tus partidas. El ZIP del adaptador no incluye el juego.

Descarga el fangame desde [Lostie Fangames](https://lostiefangames.com/juegos/pokemon-anil/).

**Versión requerida** · v4.14 para Windows

**Probado por Dani en dArkOSRE, dArkOSClone, dArkOSEN y ArkOSClone.**

**Rendimiento en R36S** · Buen rendimiento según las pruebas de Dani. Mantén R1 para acelerar el juego.

## Código del adaptador

[Explorar el código en GitHub](src/) · [Pokémon Añil.sh](src/Pok%C3%A9mon%20A%C3%B1il.sh)

Los scripts de Python preparan los recursos. Las extensiones de Ruby en game/ports gestionan la interfaz, los mapas y el contador de FPS.

- [fps_hud.rb](src/anil/game/ports/fps_hud.rb)
- [frame_opt.rb](src/anil/game/ports/frame_opt.rb)
- [port_clocks.py](src/anil/port_clocks.py)
- [prepare_rgss.py](src/anil/prepare_rgss.py)
- [portcompat.sh](src/anil/setup/portcompat.sh)

La carpeta `src/` reúne los archivos de código disponibles en el paquete de distribución. Es una publicación parcial. Faltan componentes para recompilar el port completo desde cero. Para jugar, descarga el ZIP de [Releases](https://github.com/Riosporteador124/pokemon-anil-r36s/releases/latest) y usa tu propia copia del juego.

## Instalación

1. Extrae pokemon-anil-r36s.zip en ports/ de la microSD. Deja Pokémon Añil.sh junto a la carpeta anil/.
2. Copia el ZIP, RAR, 7Z o la carpeta original del fangame en ports/anil/gamedata/. No coloques ahí el ZIP del adaptador.
3. Abre Ports → Pokémon Añil. Espera a que termine la preparación de gráficos, sonido y archivos. Select + Start cancela la preparación. Abre el port de nuevo para continuar.
4. Los siguientes arranques reutilizan los recursos preparados. Respalda anil/userdata/ antes de actualizar.

## Controles

- R1 mantenido · acelerar
- R3 · mostrar u ocultar los FPS
- Select + Start durante la preparación · cancelar y poder reanudar

## Cómo se adaptó

El juego de RPG Maker XP usa mkxp-z y RGSS en ARM32. El preparador ARM64 localiza los datos, aplica los ajustes del port y procesa los gráficos y el sonido. El firmware debe admitir ejecución y gráficos ARM32 además del preparador ARM64.

## Si no arranca

Verifica la versión del fangame y el soporte ARM32 del firmware. Si copias archivos sueltos, incluye `Game.ini` y las carpetas `Data`, `Graphics`, `Audio` y `Fonts`. El preparador también reconoce `Game.rgssad`. Esta revisión está en pruebas.

**Respaldo** · Aunque el LEEME interno dice que se conservan los originales, el preparador de consola incluye una limpieza después de la verificación. Usa siempre una copia en la microSD. Al instalar ambos fangames, sus guías y herramientas de Windows tienen nombres comunes en la raíz del ZIP. Guarda cada paquete por separado en tu PC.
