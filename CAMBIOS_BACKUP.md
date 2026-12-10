# Backup con correcciones (8 de diciembre)

Esta carpeta es una copia de la rama `roberto/layer2` que Roberto dejó en la USB (`SilicioAI.git`), con sus errores corregidos, los bloques de VGA y el input controller con mouse. **El repo de la USB no se tocó.** Todo lo que cambié está marcado en el código con un comentario `// FIX:`.

Resultado en simulación (Icarus Verilog, con modelos de las ROMs que leen los mismos `.mif`): **50 de 50 vectores pasan**, y los 10 `acc2` del primer vector son idénticos a Python. De `start` a `done` son **2,581 ciclos** (la guía esperaba "un poco más de 2,368").

## 1. Errores de Roberto que no dejaban compilar

Todos en `rtl/accelerator_core.sv`:

| Error | Qué pasaba | Cómo quedó |
|---|---|---|
| `neuron_first_layer` y `neuron_second_layer` manejaban los mismos cables `weight` y `bias` | Dos drivers en un cable, Quartus no lo deja | Cada capa tiene sus cables (`weight_L1`, `weight_L2`, ...) y el `weight_bias_multiplexer` que él ya había hecho escoge uno |
| `.output_x(x),` | Coma de más al final, error de sintaxis | Se quitó la coma |
| `.weight(weight)` en `neuron_first_layer` | Ese módulo tiene el puerto `w`, no `weight` | `.w(weight_L1)` |
| El puerto `layer` no estaba conectado | `neuron_fsm` y `mac_input_multiplexer` tenían la entrada sin nada | `accelerator_core` ahora tiene la entrada `layer` y la pasa a los dos |

## 2. Errores de lógica

**`sequencer.sv`**
- `if (n == 32)`: `n` es de 5 bits, entonces nunca llega a 32 (de 31 da la vuelta a 0). La capa 1 nunca terminaba. Ahora es `n == 31`.
- En la capa 2 nunca se hacía `n + 1` ni se volvía a mandar `start_fsm`, y al pasar de capa 1 a capa 2 ponía `start_fsm = 0`. La capa 2 no arrancaba. Ahora arranca y avanza de 0 a 9.
- `h_ram_wren` no tenía driver y `sequencer_done` nunca se ponía en 1. Ahora `h_ram_wren` hace un pulso al terminar cada neurona de capa 1 (guarda `h` en la dirección `n`), y `sequencer_done` hace un pulso al terminar el dígito 9.
- Las salidas que son pulsos (`start_fsm`, `h_ram_wren`, `start_argmax`, `valid_argmax`, `sequencer_done`) ahora vuelven a 0 solas en cada ciclo. Antes se quedaban con el valor anterior.
- `sequencer.sv` no estaba en el `.qsf`. Ya está agregado.

**`neuron_fsm.sv`**
- En capa 2 terminaba en `i == 9`. Se confundió: la capa 2 tiene 10 neuronas, pero cada una hace **32** MACs (una por cada `h`). Ahora termina en `i == 31`.
- Nueva salida `h_addr = i`. Es la dirección para leer `h[i]` de `h_ram`. Como `h_ram` tiene la misma latencia de 2 ciclos que las ROMs, se manda al mismo tiempo que `w_addr` y los dos llegan juntos al MAC.

**`accelerator_core.sv`**
- En capa 2 le daba al MAC `h`, que es el requant de la neurona que se está calculando. Tiene que ser `h[i]` leído de `h_ram`. Ahora hay una entrada `h_in` para eso.

## 3. Archivo nuevo para M5: `rtl/accelerator_top.sv`

Une el `sequencer`, el `accelerator_core`, `h_ram` y `argmax`. Es la interfaz que pide la guía: entran `start` y `pixels[63:0]`, salen `busy`, `done` y `digit[3:0]`.
- `h_ram` es de un solo puerto: cuando el sequencer escribe usa `h_ram_address`, y el resto del tiempo la FSM lee con `h_addr`.
- `done` sale un ciclo después de `sequencer_done`, porque `argmax` actualiza `digit` un ciclo más tarde.

## 4. Archivos nuevos de VGA (mi parte, M6)

| Archivo | Qué hace |
|---|---|
| `rtl/pixel_register.sv` | Los 64 bits del dibujo. `toggle_cell` + `cell_num` cambian una celda, `clear` borra todo. Al presionar Classify guarda una copia (`pixels_accel`) que no cambia mientras `busy` = 1, así se puede seguir dibujando |
| `rtl/vga_timing.sv` | Contadores de 800 × 525, `hsync`, `vsync` (activos en bajo) y `video_on` |
| `rtl/vga_controller.sv` | Dibuja el grid de 8×8 (celdas de 60 px, centrado), las celdas pintadas y el cursor rojo |
| `rtl/vga_test_top.sv` | Top para probar en la tarjeta **sin el mouse**: SW[5:0] escoge la celda, KEY1 pinta o borra, KEY2 borra todo, KEY3 clasifica, KEY0 reset, HEX0 muestra el dígito |
| `sim/tb_vga.sv` | Testbench: revisa el pixel register, mide 800 / 525 / 96 / 2 y los colores. Imprime `ALL TESTS PASSED` |

Decisiones:
- **Sin PLL.** Todo corre con `CLOCK_50` y el VGA avanza un pixel cada 2 ciclos (25 MHz). `VGA_CLK` es `CLOCK_50` dividido entre 2. Así no hay que generar el IP y no hay dos dominios de reloj. Si el profe pide PLL, se cambia sin tocar lo demás.
- Celdas numeradas como `train.py`: celda = fila × 8 + columna, fila 0 arriba. En hardware es `{row, col}`.
- Nombres: `cell` y `toggle` dieron problemas (`cell` es palabra reservada de Verilog), por eso son `cell_num` y `toggle_cell`.

Probado en simulación: con `vga_test_top`, dibujar el vector 1 con los switches y presionar KEY3 muestra **5** en HEX0, y KEY2 deja el grid vacío.

## 5. Input controller con mouse (agregado después)

Lo dejé aquí por si Roberto lo quiere usar o tomar como base. Si él escribe el suyo, solo tiene que respetar las mismas salidas: `toggle_cell`, `cell_num`, `clear`, `start`, `cursor_x` y `cursor_y`.

| Archivo | Qué hace |
|---|---|
| `rtl/ps2_port.sv` | Recibe y manda bytes por PS/2. `PS2_CLK` pasa por 2 flip-flops y un filtro, y se usa su flanco de bajada (no se usa como reloj). Las dos líneas son open drain (`0` o `'z'`) |
| `rtl/ps2_mouse.sv` | Espera 20 ms después del reset y manda `0xF4`, porque sin eso el mouse no manda movimiento. Cuando llega `0xFA`, el mouse ya está prendido. Arma los paquetes de 3 bytes y saca `dx`, `dy` y los botones. Si desconectas y conectas el mouse (`0xAA 0x00`), vuelve a mandar `0xF4` |
| `rtl/input_controller.sv` | Mueve el cursor sin salirse de 640×480. Click izquierdo en una celda = `toggle_cell` + `cell_num`. Click derecho o KEY2 = `clear`. KEY3 = `start` |
| `rtl/silicio_top.sv` | **Top final**: mouse + pixel register + acelerador + VGA + HEX0. LEDG0 = busy, LEDG1 = el mouse respondió |
| `sim/tb_input_controller.sv` | Testbench con un mouse PS/2 falso: revisa el `0xF4`, el movimiento, los bordes, los clicks, el clear, reconectar el mouse y Classify. Imprime `ALL TESTS PASSED` |

En simulación pasan todas las pruebas. En la tarjeta: si LEDG1 no prende, el mouse no contestó al `0xF4` (revisa que esté conectado antes de programar, o presiona KEY0).

## 6. Cómo probarlo en la tarjeta

1. Abre `work_quartus/silicio_ai.qpf` de esta carpeta.
2. Assignments > Settings > General: pon como top-level entity `vga_test_top` (con switches) o `silicio_top` (con el mouse).
3. Compila y programa. Conecta el monitor al VGA y el mouse al PS/2.

## 7. Lo que falta

- Ya se probó en la tarjeta (VGA + mouse + classify funcionan). El modo entrenar (sección 8) solo está probado en simulación.
- Subir esta carpeta a GitHub cuando haya internet.
- **Opcional (planeado):** mostrar el dígito y los 10 scores en la pantalla, y M7 (16 MACs).

## 8. Modo entrenar (stretch goal: que aprenda del humano)

La capa 2 (los pesos `w2`, 10 × 32) ahora vive en una RAM en vez de una ROM, así que la tarjeta la puede cambiar. La capa 1 no se toca.

**Controles (top `silicio_top`):**

| Control | Qué hace |
|---|---|
| SW17 | 1 = modo entrenar. Prende LEDG2 y HEX2 muestra el label |
| SW14–SW11 | El número correcto del dibujo (0–9, en binario) |
| KEY1 | Enseñar: clasifica el dibujo y, si sale mal, ajusta los pesos hasta que salga bien |
| SW16 | Al subirlo, "formatea": regresa los pesos originales y se olvida de todo lo aprendido |
| LEDG3 / LEDG4 | La última lección funcionó / se rindió (16 intentos sin acertar) |

KEY3 sigue clasificando normal, con o sin modo entrenar. Al programar la tarjeta también regresa a los pesos originales.

**La regla (perceptrón en la capa 2):** si sale `pred` y el correcto es `label`, para cada neurona oculta `n`:

- `w2[label][n] += h[n] >> 5`
- `w2[pred][n]  -= h[n] >> 5`

(saturado a -128..127). Se repite hasta que acierte, máximo 16 veces. Solo cambia 2 de las 10 filas.

**Archivos nuevos o cambiados:**

| Archivo | Cambio |
|---|---|
| `rtl/w2_learn_ram.sv` | Nuevo. RAM de 320 × 8 que arranca con `w2.mif` (y `w2.hex` en simulación). Misma latencia de 2 ciclos que la ROM |
| `rtl/trainer.sv` | Nuevo. La FSM que clasifica, lee `h` y `w2`, escribe los pesos nuevos, y el formateo (copia `w2_rom` a la RAM) |
| `rtl/neuron_second_layer.sv` | Usa `w2_learn_ram` en vez de `w2_rom`. Cuando el trainer es dueño (`t_own`) usa su dirección |
| `rtl/accelerator_core.sv`, `rtl/accelerator_top.sv` | Pasan los puertos del trainer (`learn`, `format`, `label`, `learn_ok`, `learn_fail`) |
| `rtl/silicio_top.sv` | SW17, SW16, SW14–SW11, KEY1, HEX2 y LEDG2–4 |
| `rtl/vga_test_top.sv` | Los puertos nuevos van a 0 (no entrena) |
| `work_python/training_Python/out/w2.hex` | Los mismos pesos de `w2.mif` en hex, solo para simulación |
| `sim/tb_trainer.sv` | Testbench del modo entrenar |
| `silicio_ai.qsf` | Se agregaron `w2_learn_ram.sv` y `trainer.sv` |

**Resultados:**

- Python (misma regla): el 1 delgado se arregla en 2 pasos y el 8 cuadrado en 4.
- `tb_trainer`: antes de aprender, 50/50 igual que Python. El 1 delgado pasa de 2 a 1, el 8 cuadrado de 5 a 8. Después de aprender, 41 de los 50 vectores de prueba salen bien contra su label (Python también da 41; antes eran 44). Después de formatear, otra vez 50/50 y el 1 delgado vuelve a dar 2. `ALL TESTS PASSED`.
- Las pruebas viejas siguen pasando: red completa 50/50 (2,581 ciclos), VGA, mouse.

**Limitaciones:**

- Aprende rápido pero también "olvida" un poco: enseñarle un dibujo raro puede empeorar otros (44 → 41 en el test). Para la demo está bien; para que de verdad mejore habría que reentrenar con más datos.
- Lo aprendido se pierde al reprogramar o al apagar (la RAM no es flash).
