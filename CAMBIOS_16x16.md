# Cambios para 16x16 (9 de diciembre)

Esta carpeta (`SilicioAI_16x16`) es la versión de 16x16 pixeles. La versión de 8x8 que ya funciona está en `SilicioAI_backup_fixes` y **no se tocó**. En el código todo lo que cambié está marcado con `// 16x16:`.

La red ahora es 256 -> 32 -> 10 (antes 64 -> 32 -> 10). Los pesos nuevos los sacó `train16.py` y están en `work_python/training_Python/out16/`. La capa 2 no cambia de tamaño, solo de valores.

## Resultados en simulación (Questa, con los pesos reales de out16)

| Testbench | Qué revisa | Resultado |
|---|---|---|
| `tb_neuron` | Las 1600 neuronas de capa 1 (50 imágenes x 32 neuronas): `acc` y `h` contra Python | **1600 / 1600**, 260 ciclos por neurona |
| `tb_accel` (nuevo) | El acelerador completo con los 50 vectores: el dígito **y los 10 logits** contra Python | **50 / 50**, 0 logits diferentes, **8,724 ciclos por imagen** |
| `tb_trainer` | 50/50 igual que Python, enseña el primer vector donde Python se equivoca, format, otra vez 50/50 | **ALL TESTS PASSED** |
| `tb_vga` | Timing VGA (800 x 525), colores con celdas de 30 px, paint / erase en el pixel register | **ALL TESTS PASSED** |
| `tb_input_controller` | Mouse falso: 0xF4, pintar arrastrando, borrar arrastrando, bordes, KEY2, replug, classify | **ALL TESTS PASSED** |

Nota sobre los ciclos: yo cuento desde el ciclo después del pulso de `start` hasta `done`. Si se cuenta también el ciclo del pulso sale 261 por neurona y 8,725 por imagen. Antes, con 8x8, eran 2,581 por imagen. A 50 MHz son unos 175 us, así que sigue siendo instantáneo para el usuario.

En `tb_trainer` el primer vector donde Python se equivoca es el 13 (es un 4 y Python dice 5). Antes de aprender da 5, después de enseñarle con `learn` da 4 (`learn_ok = 1`), y después del `format` vuelve a dar 5 y los 50 vectores otra vez son iguales a Python.

Hay un warning de Questa que sale muchas veces: `Address pointed at port A is out of bound!` en `b2_rom`. No es un error nuevo: durante la capa 1 la dirección de `b2_rom` es `n[3:0]`, que llega hasta 15, y la ROM solo tiene 10 palabras. En capa 1 ese valor no se usa (el mux escoge `b1`). También pasaba en 8x8.

## 1. IP y archivos de pesos

- `ip/w1_rom.v`: ahora son 8192 palabras (32 neuronas x 256 pesos). `address` pasa de `[10:0]` a `[12:0]`, `numwords_a = 8192`, `widthad_a = 13`, y el `init_file` apunta a `out16/w1.mif`. También cambié las líneas de "Retrieval info" para que coincidan (por si se abre en el MegaWizard). Lo mismo en `w1_rom_bb.v`, `w1_rom.cmp`, `w1_rom.inc` y `w1_rom.bsf`.
- `ip/b1_rom.v`, `ip/b2_rom.v`, `ip/w2_rom.v` (y sus `_bb.v`): solo cambié `out/` por `out16/` en el `.mif`. El tamaño es el mismo.
- `ip/h_ram.v`: sin cambios.
- `silicio_ai.qsf`: la línea de `nn_params_pkg.sv` ahora apunta a `out16/nn_params_pkg.sv`. Nada más.
- `rtl/w2_learn_ram.sv`: el `ram_init_file` (`.mif`) y el `$readmemh` (`.hex`) ahora leen de `out16/`.

## 2. Acelerador

**`neuron_fsm.sv`**
- `w_addr` pasa a 13 bits y `pix_idx` a 8 bits. El contador `i` y sus dos retrasos (`delay_1_i`, `delay_2_i`) pasan a 8 bits para poder llegar a 255.
- La dirección de pesos ahora se arma pegando bits en vez de multiplicar:
  `w_addr = (~layer) ? {neuron, i} : {4'b0, neuron[3:0], i[4:0]};`
  En capa 1 es `neuron*256 + i` y en capa 2 sigue siendo `neuron*32 + i`.
- El estado RUN de capa 1 termina en `i == 255` (antes 63). La capa 2 sigue terminando en `i == 31`.
- `h_addr` sigue siendo `i[4:0]`.

**`neuron_first_layer.sv`**: la entrada `w_addr` es de 13 bits.

**`accelerator_core.sv`**: `pixels` es de 256 bits, `w_addr` de 13 y `pix_idx` de 8. A la capa 2 le sigue llegando `w_addr[8:0]`.

**`accelerator_top.sv`**: `pixels` es de 256 bits.

`mac`, `requant`, `argmax`, `sequencer`, `trainer` y los muxes **no cambian**.

## 3. Interfaz (VGA, mouse, pixel register)

**`pixel_register.sv`**
- `pixels` y `pixels_accel` de 256 bits. `cell_num` de 8 bits (celda = fila*16 + columna).
- Entradas nuevas `paint` (pone la celda en 1) y `erase` (pone la celda en 0). Son niveles, no pulsos.
- Prioridad: `clear`, luego `erase`, luego `paint`, luego `toggle_cell`.
- La copia para el acelerador es igual que antes (`start && !busy`).

**`vga_controller.sv`**
- Celdas de 30 px (`CELL = 30`) y nuevo parámetro `N = 16`. La cuadrícula sigue midiendo 480 x 480 y empieza en x = 80.
- `col` y `row` de 4 bits. En vez de la cadena de 8 `if/else` ahora hay un `for` que compara contra el borde de cada celda (hace los mismos comparadores, solo que es más corto de escribir):
  `for (int k = 1; k < N; k++) begin if (gx >= k*CELL) col = k; if (y >= k*CELL) row = k; end`
- Los límites de la cuadrícula y las líneas del borde usan `N*CELL`.
- `painted = pixels[{row, col}]` (ahora `{row, col}` es fila*16 + columna).

**`input_controller.sv`**
- Las mismas cuentas que el VGA: `CELL = 30`, `N = 16`, `col`/`row` de 4 bits con el mismo `for`, `cell_num` de 8 bits.
- **Ya no hay clicks**, ahora se dibuja como con brocha. Se guardan `left_held` y `right_held` con cada paquete del mouse, y:
  - `paint = left_held & in_grid & ~right_held` (arrastrar con el botón izquierdo pinta)
  - `erase = right_held & in_grid` (arrastrar con el derecho borra; si están los dos, gana borrar)
  - `clear` solo viene de KEY2 (el click derecho ya no borra todo).
- Se quitó la salida `toggle_cell`.

**`silicio_top.sv`**: conecta `paint`, `erase` y `cell_num[7:0]` del input controller al pixel register (`toggle_cell` va en `1'b0`). `pixels` y `pixels_accel` de 256 bits. Actualicé el comentario de arriba: arrastrar con izquierdo = pintar, arrastrar con derecho = borrar, KEY2 = borrar todo.

**`vga_test_top.sv`** (la prueba sin mouse): `SW[7:0]` es la celda, `paint`/`erase` en 0, el cursor queda en el centro de la celda: `cursor_x = 80 + SW[3:0]*30 + 15`, `cursor_y = SW[7:4]*30 + 15`. `pixels` de 256 bits.

## 4. Testbenches (`work_quartus/sim/`)

Se corren desde `work_quartus/` para que funcionen las rutas `../work_python/training_Python/out16/`.

- `tb_neuron.sv`: reescrito. Lee las 1600 líneas de `out16/neuron_vectors.txt` y revisa `acc` y `h` de cada neurona de capa 1. Imprime los errores, los ciclos por neurona y "ALL TESTS PASSED" si son 1600/1600.
- `tb_accel.sv` (nuevo): el `accelerator_top` completo con los 50 vectores de `out16/test_vectors.txt`. Revisa el dígito y los 10 logits (el `acc` cuando `valid_argmax = 1`, en orden del 0 al 9). Imprime PASS x/50, logits diferentes y ciclos por imagen.
- `tb_trainer.sv`: 256 bits y vectores de out16. Ya no usa los dibujos de 8x8 (el "1" flaco y el "8" cuadrado): ahora busca el primer vector donde Python se equivoca y le enseña la respuesta correcta.
- `tb_vga.sv`: `cell_num` de 8 bits, celdas 0, 27 y 255, geometría de 30 px. Agregué tres checks de `paint` / `erase` en el pixel register.
- `tb_input_controller.sv`: cambié las pruebas de clicks por pruebas de arrastrar:
  - botón izquierdo en (370, 270) -> celda 153 pintada
  - arrastrar 30 + 30 a la derecha con el izquierdo -> 154 y 155 pintadas, 3 celdas en total
  - mover sin botón no pinta nada (el cursor queda en x = 460)
  - arrastrar con el derecho de regreso a x = 430 y 400 -> 155 y 154 borradas, solo queda 153
  - apretar fuera de la cuadrícula no hace nada
  - KEY2 borra todo
  - se quedan las pruebas de 0xF4, bordes, replug y classify.

## Cómo lo simulé

Questa (`C:\intelFPGA\questa_fse\win64`), con las IPs reales (`ip/*_rom.v`, `ip/h_ram.v`) y la librería `altera_mf_ver`. La librería `work` la puse en una carpeta temporal para no llenar el proyecto de archivos. Desde `work_quartus/`:

```
vlog ip/w1_rom.v ip/b1_rom.v ip/b2_rom.v ip/w2_rom.v ip/h_ram.v
vlog -sv -suppress 2892 binary_to_7segment_hex.sv ../work_python/training_Python/out16/nn_params_pkg.sv rtl/*.sv sim/tb_neuron.sv sim/tb_accel.sv sim/tb_trainer.sv sim/tb_vga.sv sim/tb_input_controller.sv
vsim -c -L altera_mf_ver tb_accel -do "run -all; quit -f"
```

El `-suppress 2892` es por `binary_to_7segment_hex.sv` (sus puertos no dicen `wire` y tiene `default_nettype none`). Quartus no se queja; ese archivo no lo cambié.

## Compilación en Quartus (9 de diciembre)

Compilé desde la línea de comandos, en `work_quartus/`:

```
C:intelFPGAquartusin64quartus_sh.exe --flow compile silicio_ai
```

Quartus Prime 22.1std, top-level `silicio_top` (ya estaba así en el `.qsf`, no lo cambié). **0 errores**, 498 warnings, tardó 35 segundos. No tuve que arreglar nada del RTL.

| Recurso | 16x16 | Disponible |
|---|---|---|
| Elementos lógicos | 1,912 (2%) | 114,480 |
| Funciones combinacionales | 1,697 | |
| Registros | 966 | |
| Bits de memoria | 72,256 (2%) | 3,981,312 |
| Bloques M9K | 13 (3%) | 432 |
| Multiplicadores de 9 bits | 5 | 532 |
| Pines | 77 | 529 |

Los 13 M9K son: `w1_rom` 8 (8192 x 8 = 64 Kbits), y uno cada uno para `b1_rom`, `b2_rom`, `w2_learn_ram`, `w2_rom` (la copia original que usa el trainer para el format) y `h_ram`. Todos leen su `.mif` de `out16/` (lo dice el reporte del Fitter, columna MIF). Ningún `.mif` faltó.

**Timing (TimeQuest, CLOCK_50 a 50 MHz = 20 ns):**

| Modelo | Fmax | Setup slack | Hold slack |
|---|---|---|---|
| Slow 1200mV 85C (el peor) | **65.52 MHz** | **+4.737 ns** | +0.330 ns |
| Slow 1200mV 0C | 72.17 MHz | | |

Pasa con margen. El camino más lento va de `neuron_fsm|delay_2_i` (el índice del pixel) por el mux de 256 a 1 de `pixels[pix_idx]` hasta el acumulador del MAC (`mac|acc[31]`): 15.2 ns de 20 ns. Es el mux que creció de 64 a 256 entradas, pero todavía cabe en el ciclo.

**Warnings (ninguno es un problema):**
- **No hay latches inferidos.**
- 23 de "truncated value with size 32": son números enteros (como `i + 1` o `k*CELL`) guardados en señales más chicas. Los valores caben en todos los casos. Varios ya estaban en 8x8 (`ps2_port`, `sequencer`, `argmax`, `trainer`, `vga_timing`).
- 448 de "assigned to location ... but does not exist in design": el `.qsf` tiene asignados todos los pines de la DE2-115 (HEX1, HEX3, LEDR, etc.) y el diseño no los usa.
- Pines sin usar o fijos: `SW[10:0]` y `SW[15]` no se usan, `LEDG[8:5]` y `VGA_SYNC_N` siempre en 0 (a propósito).
- "Design is not fully constrained": las entradas y salidas (PS/2, botones, VGA) no tienen restricciones de tiempo en el `.sdc`. Es normal en este proyecto; el reloj interno sí está restringido.

**Archivo para programar:** `SilicioAI_16x16/work_quartus/output_files/silicio_ai.sof`

(Los números de arriba son de la primera compilación. Los de la versión actual están en la sección de abajo.)

## Mejora 2: brocha 2x2 + MNIST en el entrenamiento (9 de diciembre, noche)

En la tarjeta reconocía mejor que el 8x8, pero todavía se equivocaba. Hice dos cambios.

**Respaldo:** antes de tocar nada copié `out16/` a `work_python/training_Python/out16_usps_only/` (el primer modelo 16x16, solo USPS), junto con el `train16.py` de ese momento (`train16_usps_only.py`). Para regresar a ese modelo basta con copiar esos archivos otra vez a `out16/`.

### 1. Brocha de 2x2 (hardware)

`rtl/pixel_register.sv` (marcado `// 16x16 brush:`): `paint` y `erase` ahora cambian un bloque de 2x2: la celda, la de la derecha, la de abajo y la diagonal. Así cada trazo sale de 2 celdas de grueso, como los dígitos con los que se entrenó la red. En la orilla derecha (columna 15) o abajo (fila 15) no se pintan las celdas de afuera, así que la brocha nunca se pasa a otra fila. `toggle_cell` (lo usa `vga_test_top`) sigue cambiando una sola celda.

Tests: en `tb_vga` revisé el bloque de 2x2, que borrar gana, y las orillas (celdas 15, 240 y 254 no se pasan a otra fila/columna). En `tb_input_controller` el arrastre ahora pinta un trazo de 2 de grueso (8 celdas) y el borrado deja solo 153 y 169.

### 2. MNIST en el entrenamiento (Python, `train16.py`)

- Bajé `mnist.npz` (70,000 dígitos de 28x28, 11 MB) a `work_python/training_Python/data/`.
- Lo convertí a 16x16 con el estilo de USPS: recorto el cuadro donde hay tinta (pixeles > 60), escalo para que el lado más largo mida 16 sin deformarlo (promedio de área, como el filtro BOX de PIL), lo centro y binarizo con 0.35. Se puede ver con `py train16.py --check-mnist`.
- Nueva versión "brocha" en el aumento de datos: adelgazo el dígito y lo engroso con 2x2 (igual que la brocha del mouse).
- Entrené con USPS (7,291) + 20,000 de MNIST = 27,291 originales, 463,947 imágenes después del aumento (normal, delgado, brocha, desplazados, chicos). Misma semilla 42, 32 neuronas, misma cuantización. Tardó 69 s.

Precisión con el modelo entero (int8), el mismo que hace el hardware:

| Prueba | Antes (solo USPS) | Ahora (USPS + MNIST) |
|---|---|---|
| USPS test (2,007) | 90.9% | 91.0% |
| USPS delgado | 87.1% | 87.5% |
| USPS brocha (delgado + 2x2) | 86.5% | 87.6% |
| USPS chico (11-13 celdas) | 76.5% | 77.7% |
| MNIST-16 test (2,000) | 74.8% | **93.3%** |
| MNIST-16 brocha | 77.0% | **91.5%** |

Mejora en todo, sobre todo con dígitos de otra gente (MNIST) que no son de USPS. Por eso lo dejé y lo exporté a `out16/`. M1 nuevo = 6,889. Los 50 `test_vectors` siguen siendo las primeras 50 imágenes de prueba de USPS; ahora el modelo acierta las 50. `mif_reference16.py` da 50/50 (dígito y 10 logits).

### 3. Ajuste del modo entrenar (`trainer.sv`)

Con el modelo nuevo las respuestas están más seguras, y el paso de aprendizaje de antes quedó chico. Simulé el trainer en Python: con `SHIFT = 5` solo 33 de los 50 vectores se podían enseñar su segunda opción en 16 pasos. Cambié `SHIFT` de 5 a **4** (cada paso mueve el doble): ahora son 48 de 50, y una lección cambia en promedio 3 de las otras 49 respuestas (igual que antes). Está marcado `// 16x16:`. Para regresarlo es cambiar el 4 por 5.

`tb_trainer`: como el modelo nuevo acierta los 50 vectores, ya no hay "vector donde Python se equivoca". Ahora, si no hay ninguno, toma el vector donde el modelo está menos seguro (el 3: dice 6 pero el 0 está cerca) y le enseña su segunda opción, que es lo que pasa en la tarjeta con un dibujo casi bien.

### Resultados con todo junto

| Testbench | Resultado |
|---|---|
| `tb_neuron` | 1600 / 1600, 260 ciclos por neurona |
| `tb_accel` | 50 / 50, 0 logits diferentes, 8,724 ciclos por imagen |
| `tb_trainer` | ALL TESTS PASSED (aprende el 0 en el vector 3, `learn_ok = 1`, después del format vuelve a 50/50) |
| `tb_vga` | ALL TESTS PASSED |
| `tb_input_controller` | ALL TESTS PASSED |

Quartus: **0 errores**, los mismos tipos de warnings que antes (sin latches).

| Recurso | Antes | Ahora |
|---|---|---|
| Elementos lógicos | 1,912 | 2,643 (2%) |
| Registros | 966 | 967 |
| Bits de memoria / M9K | 72,256 / 13 | 72,256 / 13 |
| Multiplicadores de 9 bits | 5 | 5 |
| Fmax (Slow 85C) | 65.52 MHz | **62.81 MHz** |
| Setup slack a 50 MHz | +4.737 ns | +4.079 ns |

Los elementos lógicos subieron porque ahora cada celda del pixel register se puede escribir desde 4 lugares (la brocha). Sigue pasando el timing a 50 MHz con margen.

**Archivo para programar:** `SilicioAI_16x16/work_quartus/output_files/silicio_ai.sof`

## Lo que falta

- Programar la tarjeta con ese `.sof` y probar dibujando grande (arrastrar con el izquierdo pinta con brocha de 2x2, con el derecho borra, KEY2 borra todo).
- Probar el modo entrenar en la tarjeta (ahora con `SHIFT = 4`).
