# display1602

Nim driver for **HD44780 character LCDs** (1602, 1604, 2004 …) connected through a **PCF8574 I2C backpack**, for the Raspberry Pi Pico (RP2040 / RP2350) with [picostdlib](https://github.com/Martinix75/picostdlib).

Version **2.0.2**. Tested with Nim 1.6.14, 2.2.8 and 2.4.2.

---

## Features

- Works with 1 to 4 line displays, up to 40 columns (16x2, 16x4, 20x4 …)
- Cursor positioning, single characters, strings, centered strings
- Scrolling text animations with several modes (`shiftString`, `shiftChar`)
- Up to 8 custom characters (CGRAM)
- Display on/off, cursor show/hide/blink, backlight on/off
- Each display is an `Lcd` object, so you can drive several displays at once
- Each byte goes to the LCD in a single I2C transaction

## Supported hardware

| Display | `numLines` | `numColum` |
|---------|-----------:|-----------:|
| 1602    | 2          | 16         |
| 1604    | 4          | 16         |
| 2002    | 2          | 20         |
| 2004    | 4          | 20         |

The display must have the usual **PCF8574 / PCF8574A I2C backpack**:

| PCF8574 bit | LCD pin   |
|-------------|-----------|
| P0          | RS        |
| P1          | RW        |
| P2          | E         |
| P3          | Backlight |
| P4–P7       | D4–D7     |

The default I2C address is **0x27** (PCF8574) or **0x3F** (PCF8574A).

### Wiring (example)

| Backpack | Pico               |
|----------|--------------------|
| GND      | GND                |
| VCC      | VBUS (5 V)         |
| SDA      | GP2 (I2C1 SDA)     |
| SCL      | GP3 (I2C1 SCL)     |

> ⚠️ Most backpacks have pull-up resistors to VCC. If you power the backpack at 5 V, SDA/SCL get pulled up to 5 V, and the RP2040/RP2350 GPIOs are **not 5 V tolerant**. Use an I2C level shifter, or remove or replace the backpack's pull-ups.

## Installation

Copy `display1602.nim` into your project and import it. Your project must use picostdlib.

```nim
import display1602
```

## Quick start

```nim
import picostdlib
import picostdlib/hardware/[i2c, gpio]
import picostdlib/pico/[time, stdio]
import display1602

stdioInitAll()
const sda = 2.Gpio
const scl = 3.Gpio

discard i2c1.init(100_000)
sda.setFunction(I2C); sda.pullUp()
scl.setFunction(I2C); scl.pullUp()

var lcd = initDisplay(i2c = i2c1, lcdAdd = 0x27'u8, numLines = 2, numColum = 16)

lcd.moveTo(0, 0)
lcd.putString("Hello")
lcd.moveTo(0, 1)
lcd.centerString("Nim on Pico")
```

---

## API reference

Columns and rows start at **0**: on a 16x2 display the columns are 0–15 and the rows are 0–1.

### Initialization

#### `initDisplay(i2c, lcdAdd, numLines, numColum): Lcd`
Sets up the display and returns the `Lcd` object. After this the display is cleared and on, the backlight is on, the cursor is hidden and at 0,0.

| Parameter  | Type           | Description                              |
|------------|----------------|------------------------------------------|
| `i2c`      | `ptr I2cInst`  | I2C block in use (`i2c0` or `i2c1`)      |
| `lcdAdd`   | `uint8`        | I2C address of the backpack (0x27, 0x3F) |
| `numLines` | `uint8`        | number of lines (max 4)                  |
| `numColum` | `uint8`        | number of columns (max 40)               |

> Use the right `numColum`. On 4-line displays, rows 2 and 3 are addressed as *row 0/1 + numColum*. With the wrong value they show up shifted.

### Cursor and text

#### `moveTo(columx, rowx: uint8)`
Moves the cursor. Values outside the display are clamped to the last column or row.

#### `putChar(charx: char)`
Writes one character at the cursor and moves the cursor one column right. Characters past the last column are discarded (no wrap to the next line). Use `char(0)` … `char(7)` for custom characters.

#### `putString(strg: string)`
Writes a string starting at the cursor. Characters past the right edge are discarded.
If the string is **longer than the display width**, it is scrolled across the line with `shiftString` instead, at the default speed. This call **blocks** until the animation ends (about 400 ms per character).

#### `centerString(strg: string)`
Writes the string centered on the cursor's current row. Strings as wide as the display or wider start at column 0.

```nim
lcd.moveTo(0, 1)            # pick the row
lcd.centerString("Ver 2.0.1")
```

#### `clearLine()`
Clears the cursor's row and puts the cursor at column 0 of that row.

#### `clear()`
Clears the whole display and puts the cursor at 0,0.

### Animations

These calls are **blocking**: they return when the animation ends.

#### `shiftString(strg, speed = 400, dir = true, cross = false, effect = 0)`
Scrolls a string along the cursor's current row.

| Parameter | Description |
|-----------|-------------|
| `speed`   | delay between steps, in ms |
| `dir`     | `true`: the text comes in from the **right** and moves left. `false`: it comes in from the **left** and moves right |
| `cross`   | `false`: the text stops when it is fully on screen. `true`: it keeps moving, as set by `effect` |
| `effect`  | used only with `cross = true`. `0`: the text crosses the whole display and leaves on the other side. `1`: the text crosses the display and stops at the opposite edge |

```nim
lcd.moveTo(0, 0)
lcd.shiftString("Nim", speed = 200, dir = true, cross = true, effect = 0)
```

#### `shiftChar(charx: char, speed = 400, dir = true)`
Moves one character along the cursor's current row.
`dir = true`: from the current column to the **right** edge. `dir = false`: from the right edge to column 0.

> `dir = true` moves `shiftChar` to the right but `shiftString` to the left. This is how the API has always worked, and it was kept for backward compatibility.

### Custom characters

#### `customChar[T](location: uint8, charmap: array[0..7, T])`
Stores a custom 5x8 character in CGRAM slot `location` (0–7). Each array element is one pixel row, and bits 4..0 are the pixels from left to right. To print it, use `putChar(char(location))`.

```nim
let nim = [0x00, 0x11, 0x15, 0x15, 0x1f, 0x1b, 0x1f, 0x00]
lcd.customChar(0, nim)
lcd.moveTo(0, 0)
lcd.putChar(char(0))
```

### Display, cursor and backlight

| Procedure          | Description                                 |
|--------------------|---------------------------------------------|
| `displayOn()`      | turns the display on (the contents stay)    |
| `displayOff()`     | turns the display off (the contents stay)   |
| `showCursor()`     | shows the underline cursor                  |
| `hideCursor()`     | hides the cursor                            |
| `blinkCursorOn()`  | shows the blinking block cursor             |
| `blinkCursorOff()` | shows the cursor without blinking           |
| `backLightOn()`    | turns the backlight on                      |
| `backLightOff()`   | turns the backlight off; it stays off until `backLightOn()` |

---

## Example included in the module

Compile `display1602.nim` itself as the main module (`when isMainModule`). You get a demo that shows a custom character, a centered title and the library version on a 16x2 display at address 0x27 (I2C1, GP2/GP3).

## Troubleshooting

| Symptom | Likely cause |
|---------|--------------|
| Blank screen, backlight on | wrong I2C address (try 0x3F), or contrast trimmer on the backpack |
| Row of full blocks only | display not initialized: check the wiring and the address |
| Rows 2/3 shifted on a 4-line display | wrong `numColum` in `initDisplay` |
| Program "freezes" while writing | `putString` with a string longer than the display starts a blocking scroll |

---

## Changelog

### 2.0.1
- `moveTo`: rows 2 and 3 of 4-line displays now go to the correct address (before, they were written over rows 0 and 1)
- `lcdFormatStr`: fixed an out-of-range index that made scrolling crash with Nim 2.x
- `lcdCross`, `centerString`, `putString`: no more `uint8` underflows or truncations with long strings
- `clearLine`, `shiftChar`: they use `numColum` and no longer overwrite the first character of row 2/3
- Backlight: the state is now kept in the `Lcd` object and stays as set (no globals)
- Init: power-up delay and an explicit Function Set (4-bit, number of lines)
- I2C: proper STOP at the end of each transaction; one transaction per byte instead of four (faster)
- `putChar`: characters past the right edge are discarded instead of overwriting the last column

### 2.0.0
- `Lcd` changed from `ref object` to `object`
- Ported to the new picostdlib module layout

## Credits

The structure and the command sequence come from the [python_lcd](https://github.com/dhylands/python_lcd) project by Dave Hylands (MIT License).

## License

MIT License. Copyright (c) 2022 Martin Andrea (Martinix75)
