# 16 MACs (9 de diciembre)

Pregunta: ¿con 16 MACs el acelerador es más rápido? **Sí: 8.4 veces más rápido** (de 8,724 a 1,044 ciclos por imagen), con los mismos resultados bit por bit.

Esta carpeta (`SilicioAI_16x16_16mac`) es una copia de `SilicioAI_16x16` (la versión de 1 MAC que funciona). **Esa carpeta y la de 8x8 no se tocaron.** Todo lo nuevo está marcado en el código con `// 16 MAC:`.

## La idea

Antes, una neurona de la capa 1 hacía 256 multiplicaciones, una por ciclo (256 ciclos).
Ahora hay **16 carriles de multiplicación** que trabajan al mismo tiempo: en cada ciclo entran 16 pixeles y sus 16 pesos, se hacen las 16 multiplicaciones, un árbol de sumadores las junta y el resultado entra al acumulador. Una neurona ahora tarda **256 / 16 = 16 ciclos**.

```
pixel[b*16+0]  x w[0]  ─┐
pixel[b*16+1]  x w[1]  ─┤
      ...               ├─ árbol de sumas ─> acc = acc + suma
pixel[b*16+15] x w[15] ─┘
```

Como la suma es la misma (solo en otro orden), `acc1` y `h` salen exactamente iguales que en Python.

Escogí paralelizar **dentro de cada neurona** (16 pixeles a la vez) y no 16 neuronas a la vez, porque así:
- el `sequencer`, `h_ram`, `requant` y `argmax` **no cambian** (se sigue calculando una neurona a la vez),
- la capa 2, `w2_learn_ram` y el `trainer` **no cambian** (el modo entrenar sigue igual),
- `tb_neuron` funciona sin cambios.

La otra opción (16 neuronas en paralelo) daría unos ~920 ciclos, casi lo mismo, pero hay que cambiar el sequencer, poner 16 requant y escribir `h_ram` 16 veces por grupo.

## Cambios

**Pesos (Python)**
- `work_python/training_Python/make_w1_wide.py` (nuevo): lee `out16/w1.hex` y escribe `out16/w1_wide.mif` y `.hex`: **512 palabras de 128 bits**. La palabra `{neurona, bloque}` tiene los 16 pesos de los pixeles `bloque*16 + 0..15`; el peso del carril k está en los bits `[8k+7:8k]`. Son los mismos pesos, solo acomodados de otra forma. El script revisa que cada carril sea igual a `w1.hex`.
- `train16.py`: al final de `export()` también escribe `w1_wide.mif`, para que si se vuelve a entrenar salga solo.

**IP**
- `ip/w1_wide_rom.v` (nuevo, copia a mano de `w1_rom.v`): altsyncram ROM de 512 x 128, dirección de 9 bits, entrada y salida registradas (latencia de 2 ciclos, igual que antes), `init_file = out16/w1_wide.mif`.
- `silicio_ai.qsf`: `ip/w1_rom.qip` cambió por `ip/w1_wide_rom.v`, y `rtl/mac.sv` por `rtl/mac16.sv`.

**RTL**
- `rtl/mac16.sv` (nuevo): 16 carriles `x[k] * w[k]` + árbol de sumas + un acumulador de 32 bits. En la capa 1 los 16 carriles reciben pixeles (0 o 1) y pesos de `w1_wide_rom`. En la capa 2 solo trabaja el carril 0 (`h[i] * w2`), igual que el `mac` de antes. `load` (bias) le gana a `en`, como antes.
- `rtl/neuron_fsm.sv`: en la capa 1 el estado RUN termina en `i == 15` (antes 255). La dirección de pesos de la capa 1 es `{neurona, i[3:0]}` (9 bits). La capa 2 queda igual (`i == 31`).
- `rtl/neuron_first_layer.sv`: usa `w1_wide_rom` y saca los 16 pesos (128 bits).
- `rtl/accelerator_core.sv`: arma `px16[k] = pixels[{bloque, k}]` (16 pixeles del bloque) y usa `mac16` en lugar de `mac`.
- No cambiaron: `sequencer`, `requant`, `argmax`, `h_ram`, `w2_learn_ram`, `trainer`, `pixel_register`, VGA, mouse.

## Resultados en simulación (Questa, pesos reales de out16)

| Testbench | Resultado |
|---|---|
| `tb_neuron` | **1600 / 1600** neuronas igual a Python, **20 ciclos por neurona** (antes 260) |
| `tb_accel` | **50 / 50**, los 10 logits iguales a Python, **1,044 ciclos por imagen** (antes 8,724) |
| `tb_trainer` | ALL TESTS PASSED (aprende el 0 en el vector 3, después del format vuelve a 50/50) |
| `tb_vga` | ALL TESTS PASSED |
| `tb_input_controller` | ALL TESTS PASSED |

## Compilación en Quartus

0 errores, sin latches, los mismos tipos de warnings que la versión de 1 MAC.

| | 1 MAC | 16 MACs |
|---|---|---|
| Ciclos por imagen | 8,724 | **1,044** (8.4x menos) |
| Tiempo por imagen a 50 MHz | 174 µs | **21 µs** |
| Ciclos por neurona (capa 1) | 260 | 20 |
| Elementos lógicos | 2,643 | 2,955 (+312) |
| Registros | 967 | 959 |
| Bloques M9K | 13 | 13 |
| Bits de memoria | 72,256 | 72,256 |
| Multiplicadores de 9 bits | 5 | 5 |
| Fmax (Slow 85C) | 62.81 MHz | **56.15 MHz** |
| Setup slack a 50 MHz | +4.079 ns | +2.191 ns |

- Los multiplicadores embebidos no subieron: en la capa 1 `x` es 0 o 1, así que cada "multiplicación" es solo un AND, y Quartus lo hace con lógica normal. Por eso solo cuesta 312 elementos lógicos más.
- La memoria es la misma: los mismos 65,536 bits de pesos, solo que más anchos (la ROM usa 8 M9K igual que antes).
- La Fmax bajó de 62.8 a 56.2 MHz porque el árbol de sumas está en el mismo ciclo que el acumulador. Sigue pasando a 50 MHz con +2.2 ns de margen. El camino más lento va de la memoria de w2 (capa 2, carril 0) por el árbol de sumas al acumulador.

**Archivo para programar:** `SilicioAI_16x16_16mac/work_quartus/output_files/silicio_ai.sof`

## ¿Se puede más rápido?

De los 1,044 ciclos, la capa 1 ahora son unos ~700 (32 neuronas x ~22) y la capa 2 unos ~350 (10 neuronas x ~37), así que la capa 2 ya es un tercio del tiempo. Si la capa 2 también usara los 16 carriles (2 ciclos por neurona) se bajaría a unos ~750 ciclos (otro 1.4x), pero hay que guardar los 32 `h` en registros en vez de `h_ram`, hacer `w2` ancha y cambiar el `trainer`. No lo hice.

## Mejora 3: ver el argmax en la pantalla (9 de diciembre, noche)

Antes solo se veía el dígito ganador en HEX0. Ahora la VGA también enseña **los 10 puntajes (logits)** de la última clasificación, en los 80 px libres a cada lado de la cuadrícula. Así se ve no solo qué número ganó, sino **qué tan seguro** está la red y cuál fue el segundo lugar.

![frame](vga_frame_argmax.png)

(`vga_frame_argmax.png`: un frame completo de 640x480 sacado de la simulación, después de clasificar el vector de prueba 0, que es un 9.)

- **Izquierda (x 0-79):** 10 filas de 48 px, el 0 arriba. Cada fila tiene el dígito chiquito en 7 segmentos (12x22 px) y una barra. La barra del ganador siempre mide 50 px, y las demás son más cortas según qué tan atrás quedaron.
- **Derecha (x 560-639):** el dígito ganador grande (50x90 px, 7 segmentos).
- El ganador sale en blanco y los demás en gris (`606060`, el mismo de las líneas de la cuadrícula).
- Antes de la primera clasificación los dos paneles están vacíos.
- El cursor se sigue dibujando encima de todo, y HEX0 sigue igual.

**La fórmula de la barra:** `barra = 50 - min(50, (max - logit) >> 7)`.
No usa divisores: una resta, un corrimiento y una comparación por dígito. Escogí `K = 7` (dividir entre 128) viendo los logits reales de `out16/test_vectors.txt`:
- en las 50 imágenes, el segundo lugar queda entre 460 y 4,001 atrás (mediana 1,851), o sea 3 a 31 px más corto (mediana 14 px);
- los últimos lugares quedan ~6,000 atrás y casi desaparecen.

Con `K = 8` el segundo lugar quedaría solo ~7 px más corto y casi no se notaría.

Ejemplo (vector 0, un 9): 9 → 50 px, 4 → 45, 8 → 39, 7 → 30, 0 → 29, 2 → 26, 3/5/6 → 25, 1 → 16.

### Cambios

- `rtl/accelerator_top.sv`: guarda los 10 logits conforme salen hacia argmax (d0..d9) y el máximo. Cuando termina (`done`) los copia a las salidas nuevas `scores` (10 x 32 bits), `score_max`, `score_digit` y `scores_valid`. Se quedan así hasta la siguiente clasificación, para que la pantalla nunca vea una clasificación a medias.
- `rtl/logit_bars.sv` (nuevo): convierte los logits en 10 largos de barra (0-50 px), todo con registros, para que esa cuenta no quede en el camino de la VGA.
- `rtl/seg7_shape.sv` (nuevo): dibuja un dígito de 7 segmentos con rectángulos (solo comparadores, sin ROM de fuente). Se usa dos veces: chiquito para las etiquetas y grande para el ganador.
- `rtl/vga_controller.sv`: entradas nuevas `gui_valid`, `gui_digit`, `bar_len` y los dos paneles. La fila del panel izquierdo se saca con comparadores (`y >= k*48`), igual que las filas de la cuadrícula.
- `rtl/silicio_top.sv`: conecta `accelerator_top` → `logit_bars` → `vga_controller`. `rtl/vga_test_top.sv`: el panel apagado.
- `silicio_ai.qsf`: se agregaron `seg7_shape.sv` y `logit_bars.sv`.
- Copia de lo de antes: `work_quartus/rtl_before_argmax_gui/` y `work_quartus/sim_before_argmax_gui/`.

### Pruebas

- `tb_accel`: además del dígito y los logits, revisa que `scores` tenga los 10 logits de Python, `score_max` y `score_digit` correctos, y `scores_valid = 0` antes de empezar. **50 / 50.**
- `tb_vga`: 15 pruebas nuevas:
  - paneles vacíos antes de clasificar;
  - barra del ganador llena (50 px, blanca);
  - barra de otro dígito más corta y gris;
  - segmentos de las etiquetas;
  - segmentos prendidos y apagados del 2 grande;
  - el cursor encima del dígito.
- `tb_frame.sv` (nuevo): clasifica el vector 0 y guarda un frame completo en `.ppm`. `work_python/training_Python/ppm_to_png.py` (nuevo, sin PIL) lo pasa a PNG.
- `tb_neuron`, `tb_trainer` y `tb_input_controller` siguen pasando.

Es **el mismo RTL** que en la versión de 1 MAC (los mismos archivos copiados), y el frame de `tb_frame` sale idéntico en las dos.

### Quartus (16 MACs)

| Recurso | Antes | Con el argmax en pantalla |
|---|---|---|
| Elementos lógicos | 2,955 | 4,173 (4%) |
| Registros | 959 | 1,733 |
| Bits de memoria / M9K | 72,256 / 13 | 72,256 / 13 |
| Multiplicadores de 9 bits | 5 | 5 |
| Fmax (Slow 85C) | 56.15 MHz | 55.30 MHz |
| Setup / hold slack | +2.191 / +0.354 ns | +1.918 / +0.320 ns |

0 errores, sin latches. Sigue pasando a 50 MHz.

**Archivo para programar:** `SilicioAI_16x16_16mac/work_quartus/output_files/silicio_ai.sof`

## Lo que falta

- Programar la tarjeta con el `.sof` de esta carpeta y probar que se ve y clasifica igual (para la persona no se nota: 174 µs y 21 µs son instantáneos; la mejora es para el reporte).
- Decidir cuál versión presentar. Las dos dan los mismos resultados.
