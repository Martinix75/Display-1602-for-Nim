#[
  display1602.nim - Native Nim driver for HD44780 character LCDs (I2C)
  ====================================================================

  Description:
    Driver for HD44780 (and compatible) alphanumeric character LCDs
    connected through a PCF8574 / PCF8574A I2C I/O expander backpack,
    using the controller in 4-bit mode.
    Supports 1 to 4 line displays up to 40 columns (1602, 1604, 2004),
    cursor positioning, characters and strings, centered text,
    blocking scroll animations, up to 8 custom characters (CGRAM),
    display on/off, cursor show/hide/blink and backlight control.
    Multiple displays can be driven at once (one Lcd object each).

  Target:     Raspberry Pi Pico / Pico 2 (RP2040 / RP2350)
  Depends:    picostdlib  (https://github.com/Martinix75/picostdlib)
  Bus:        I2C, address 0x27 (PCF8574) or 0x3F (PCF8574A)
  Datasheet:  HD44780: https://www.sparkfun.com/datasheets/LCD/HD44780.pdf
              PCF8574: https://www.ti.com/lit/ds/symlink/pcf8574.pdf

  Version:    2.0.2
  Tested:     Nim 1.6.14, 2.2.8, 2.4.2, picostdlib, RP2040,
              16x2 and 4-line displays
  Author:     Martin Andrea (Martinix75)
  Credits:    derived from python_lcd by Dave Hylands (MIT)
              https://github.com/dhylands/python_lcd

  SPDX-License-Identifier: MIT

  The MIT License (MIT)
  Copyright (c) 2022-2026 Martin Andrea (Martinix75)

  Permission is hereby granted, free of charge, to any person obtaining
  a copy of this software and associated documentation files (the
  "Software"), to deal in the Software without restriction, including
  without limitation the rights to use, copy, modify, merge, publish,
  distribute, sublicense, and/or sell copies of the Software, and to
  permit persons to whom the Software is furnished to do so, subject to
  the following conditions:

  The above copyright notice and this permission notice shall be
  included in all copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
  EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
  MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
  IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
  CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
  TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
  SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
]#

from strutils import repeat  # [+]
import picostdlib
import picostdlib/hardware/[i2c, gpio]
import picostdlib/pico/[time, stdio]


const
  disp1602Ver* = "2.0.2" #not moor REF.  # [~]
  lcdClr = 0x01
  lcdHome = 0x02
  lcdEntryMode = 0x04
  lcdEntryInc = 0x02
  lcdEntryShift = 0x01
  lcdOnCtrl = 0x08
  lcdOnDisplay = 0x04
  lcdOnCursor = 0x02
  lcdOnBlink = 0x01
  lcdMove = 0x10
  lcdMoveDisp = 0x08
  lcdMoveRight = 0x04
  lcdFunction = 0x20
  lcdFunction8Bit = 0x10
  lcdFunction2Lines = 0x08
  lcdFunction10Dots = 0x04
  lcdFunctionReset = 0x30
  lcdCgRam = 0x40
  lcdDdRam = 0x80
  lcdShiftBackLight = 0x03
  lcdShiftData = 0x04
  lcdMaskE = 0x04
  lcdMaskRs = 0x01
  lcdMaskRw = 0x02

type
  Lcd* =  object #ver 2.0.0 not more ref.
    i2c: ptr I2cInst
    lcdAdd: uint8
    numLines, numColum: uint8
    cursorX, cursorY: uint8
    backLight: bool # MOD 2: stato retroilluminazione (true = accesa)  # [+]

#---------- declaration of private procedures ----------
proc lcdSendByte(self: Lcd, valore: uint8)
proc lcdWriteWord(self: Lcd, command: uint8)
proc lcdSendNibbles(self: Lcd, value: uint8, rs: bool) # MOD 4  # [+]
proc lcdSendCommandInit(self: Lcd, comm: uint8)
proc lcdSendCommand(self: Lcd, comm: uint8)
proc lcdWriteData(self: Lcd, data: uint8)
proc lcdFormatStr(self: Lcd, strg: string, dir: bool): string
proc lcdShiftSx(self: var Lcd, strg: string, speed: uint16, dir: bool, cross=false, effect: uint8)
proc lcdShiftDx(self: var Lcd, strg: string, speed: uint16, dir: bool, cross=false, effect: uint8)
proc lcdCross(self: Lcd, strg: string, dir: bool, effect: uint8=0): string
proc makeArray[T](charmap: array[0..7, T]): array[0..7, uint8]
proc addHead(strg: string, chr: char): string

#---------- declaration of public procedures ----------
proc initDisplay*(i2c: ptr I2cInst, lcdAdd:uint8, numLines:uint8, numColum:uint8): Lcd
proc clearLine*(self: var Lcd)
proc clear*(self: var Lcd)
proc moveTo*(self: var Lcd, columx, rowx: uint8)
proc putChar*(self: var Lcd, charx: char)
proc putString*(self: var Lcd, strg: string)
proc centerString*(self: var Lcd, strg: string)
proc shiftChar*(self: var Lcd, charx: char, speed: uint16=400, dir=true)
proc shiftString*(self: var Lcd, strg: string, speed: uint16=400, dir=true, cross=false, effect: uint8=0)
proc customChar*[T](self: var Lcd, location: uint8, charmap: array[0..7, T])
proc displayOn*(self: Lcd)
proc displayOff*(self: Lcd)
proc backLightOn*(self: var Lcd)  # [~])
proc backLightOff*(self: var Lcd)  # [~]
proc hideCursor*(self: Lcd)

#---------- private procedures ----------
proc lcdSendByte(self: Lcd, valore: uint8) =
  let addVal = valore.unsafeAddr
  let lenn = csize_t(1)#valore.len*seizeof(valore))
  discard writeBlocking(self.i2c, self.lcdAdd.I2CAddress, addVal, lenn, false)  # [~]

proc lcdWriteWord(self: Lcd, command: uint8) =
  var temp = command
  if self.backLight:  # [~]
    temp = temp or 0x08
  else:
    temp = temp and 0xf7
  #print("WriteWord: " & $temp & '\n')
  self.lcdSendByte(temp)

proc lcdSendNibbles(self: Lcd, value: uint8, rs: bool) =  # [+]
  var base: uint8 = 0  # [+]
  if rs: base = base or lcdMaskRs  # [+]
  if self.backLight: base = base or uint8(1 shl lcdShiftBackLight)  # [+]
  let hi = base or (((value shr 4) and 0x0f) shl lcdShiftData)  # [+]
  let lo = base or ((value and 0x0f) shl lcdShiftData)  # [+]
  var buf = [hi or lcdMaskE, hi, lo or lcdMaskE, lo]  # [+]
  discard writeBlocking(self.i2c, self.lcdAdd.I2CAddress, buf[0].addr, csize_t(buf.len), false)  # [+]

proc lcdSendCommandInit(self: Lcd, comm: uint8) = #ok tramette correto l'init!!
  var buf: uint8
  buf = comm and 0xf0
  buf = buf or 0x04
  self.lcdWriteWord(buf)
  #print("CommandIni1: " & $buf & '\n')
  sleepMs(2)
  buf = buf and 0xfb
  self.lcdWriteWord(buf)
  #print("CommandIni2: " & $buf & '\n')

proc lcdSendCommand(self: Lcd, comm: uint8) =  #ok funziona!!!
  self.lcdSendNibbles(comm, rs = false)  # [+]
  if comm <= 3:
    sleepMs(5)

proc lcdWriteData(self: Lcd, data: uint8) =
  self.lcdSendNibbles(data, rs = true)  # [+]

proc makeArray[T](charmap: array[0..7, T]): array[0..7, uint8] =
  for index in countup(0,7):
    result[index] = uint8(charmap[index])

proc lcdFormatStr(self: Lcd, strg: string, dir: bool): string = #controlla la lunghezza delal stringa
  let n = int(self.numColum)  # [+]
  if strg.len <= n:  # [+]
    result = strg  # [+]
  elif dir == false:  # [+]
    result = strg[0 ..< n]            # entra da sinistra: si tiene la testa  # [+]
  else:  # [+]
    result = strg[strg.len - n .. ^1] # entra da destra: si tiene la coda  # [+]

proc addHead(strg: string, chr: char): string =
  result.add(chr & strg)


proc lcdShiftSx(self: var Lcd, strg: string, speed: uint16, dir: bool, cross=false, effect: uint8) =
  var strgCopy = strg
  var dinamicString: string
  if cross == true:
    strgCopy = self.lcdCross(strgCopy, dir, effect)
  self.clearLine()
  for charx in countup(0, len(strgCopy) - 1):#0..len(strg) - 1:
    dinamicString.add(strgCopy[charx]) #aggiunge una lettera ad ogni ciclo
    var fString = self.lcdFormatStr(dinamicString, dir) #controlla e manipola la stringa se troppo grande
    self.cursorX = self.numColum - uint8(len(fString)) #calcola posizione inizio stringa
    self.moveTo(self.cursorX, self.cursorY) #muovi ora il cursore li
    self.putString(fString) #stampa la stringa
    sleepMs(speed)

proc lcdShiftDx(self: var Lcd, strg: string, speed: uint16, dir: bool, cross=false, effect: uint8) =
  var strgCopy = strg
  var dinamicString: string
  if cross == true:
    strgCopy = self.lcdCross(strgCopy, dir, effect)
  self.clearLine()
  for charx in countdown(len(strgCopy)-1,0): #aggiunge una lettera ad ogni ciclo
    dinamicString = dinamicString.addHead(strgCopy[charx]) #aggiunge il carattere in testa e non in coda
    var fString = self.lcdFormatStr(dinamicString, dir) #controlla e manipola la stringa se troppo grande
    self.cursorX = 0
    self.moveTo(self.cursorX, self.cursorY) #muovi ora il cursore li
    self.putString(fString) #stampa la stringa
    sleepMs(speed)

proc lcdCross(self: Lcd, strg: string, dir : bool, effect: uint8): string =
  var addSpace = 0  # [~]
  if effect == 0:
    addSpace = int(self.numColum)                    # la stringa esce del tutto  # [~]
  elif effect == 1:
    addSpace = max(0, int(self.numColum) - strg.len) # si ferma sul bordo opposto  # [~]
  let buildString = repeat(' ', addSpace)  # [~]
  if dir == true:
    result = strg & buildString
  else:
    result = buildString & strg

proc initDisplay(self: var Lcd) =
  sleepMs(50) # MOD 5: attesa accensione LCD (datasheet: >40 ms dopo Vcc)  # [+]
  self.lcdSendCommandInit(lcdFunctionReset)
  sleepMs(5)
  self.lcdSendCommandInit(lcdFunctionReset)
  sleepMs(5)
  self.lcdSendCommandInit(lcdFunctionReset)
  sleepMs(5)
  self.lcdSendCommandInit(lcdFunction)
  sleepMs(5)
  if self.numLines > 4:
    self.numLines = 4
  if self.numColum > 40:
    self.numColum = 40
  var funcSet: uint8 = lcdFunction  # [+]
  if self.numLines > 1:  # [+]
    funcSet = funcSet or lcdFunction2Lines  # [+]
  self.lcdSendCommand(funcSet)  # [+]
  self.cursorX = 0
  self.cursorY = 0
  self.backLight = true  # [~]
  self.displayOff()
  self.backLightOn
  self.clear()
  self.lcdSendCommand(lcdEntryMode or lcdEntryInc)
  self.hideCursor()
  self.displayOn()

#---------- public procedures ----------
proc moveTo*(self: var Lcd, columx, rowx: uint8) =
  ## Move the cursor to the indicated position
  ##
  runnableExamples:
    self.moveTo(0,5)
  ## **Parameters:**
  ## - *columx* = position colum cursor.
  ## - *rowx* = position row cursor.
  self.cursorX = min(columx, self.numColum - 1)  # [~]
  self.cursorY = min(rowx, self.numLines - 1)  # [~]
  var addrx = self.cursorX and 0x3f
  if (self.cursorY and 0x01) == uint8(1):
    addrx = addrx + 0x40
  if (self.cursorY and 0x02) != 0:  # [~]
    addrx = addrx + self.numColum
  self.lcdSendCommand(lcdDdRam or addrx)

proc putChar*(self: var Lcd, charx: char) = #prints a single character
  ## Write an ASCII character from the position indicated with moveTo()
  ##
  runnableExamples:
    self.moveTo(0,5)
    self.putChar('#')
  ## **Parameters:**
  ## - *charx* = ascii char.
  if self.cursorX < self.numColum:  # [+]
    self.lcdWriteData(uint8(ord(charx)))  # (solo rientrata sotto l'if)
    self.cursorX = self.cursorX + 1       # (solo rientrata sotto l'if)

proc shiftChar*(self: var Lcd, charx: char, speed: uint16=400, dir=true) = #move the single character on the line
  ##  and move the single ASCII character on the display
  ##
  runnableExamples:
    self.moveTo(0,0)
    self.shiftChar('#', 300, true)
  ## **Parameters:**
  ## - *charx* = ascii char
  ## - *speed* = display crossing speed, dir =
  let row = self.cursorY  # [+]
  let last = int(self.numColum) - 1  # [+]
  if dir == true: # da cursorX attuale verso destra  # [+]
    for x in int(self.cursorX) .. last:  # [+]
      self.moveTo(uint8(x), row)  # [+]
      self.lcdWriteData(uint8(ord(charx)))  # [+]
      sleepMs(speed)  # [+]
      self.moveTo(uint8(x), row)  # [+]
      self.lcdWriteData(uint8(ord(' ')))  # [+]
  else:           # dall'ultima colonna verso sinistra  # [+]
    for x in countdown(last, 0):  # [+]
      self.moveTo(uint8(x), row)  # [+]
      self.lcdWriteData(uint8(ord(charx)))  # [+]
      sleepMs(speed)  # [+]
      self.moveTo(uint8(x), row)  # [+]
      self.lcdWriteData(uint8(ord(' ')))  # [+]
  self.moveTo(self.cursorX, row) # riallinea il cursore hardware  # [+]

proc putString*(self: var Lcd, strg: string) = #print the string on the display
  ## Write  string ASCII character from the position indicated with moveTo()
  ##
  runnableExamples:
    self.moveTo(7,0)
    self.putString("Hello Nim")
  ##
  ## **Parameters:**
  ## - *strg* = string to write in the display
  if len(strg) <= int(self.numColum):  # [~]
    for charx in strg:
      self.putChar(charx)
      #sleepMs(5)
  else:
    self.shiftString(strg)

proc shiftString*(self: var Lcd, strg: string, speed: uint16=400, dir=true, cross=false, effect: uint8=0) =
  ## Write and move the string on the display
  ##
  runnableExamples:
    shiftString("Nim", 200, false, false, 0)
  ##
  ## **Parameters:**
  ## - *strg* = string to write in the display.
  ## - *speed* = croll speed of the string.
  ## - *dir* = direction of the scrolling of the string.
  ## - *cross* = if the string has to cross the whole display or stop.
  ## - *effect* = if the string has to get out of the display.
  if dir == true:
    self.lcdShiftSx(strg, speed, dir, cross, effect) #sx
  else:
    self.lcdShiftDx(strg, speed, dir, cross, effect) #dx

proc clearLine*(self: var Lcd) =
  ## Clear the only line where the cursor is located
  ##
  runnableExamples:
    self.moveTo(0,0)
    self.clearLine()
  self.moveTo(columx = 0, rowx = self.cursorY) #moves the cursor to the beginning of the line  # [~]
  for _ in 1 .. int(self.numColum):            #repeat how many columns there are  # [~]
    self.lcdWriteData(uint8(ord(' '))) #print "empty" character
  self.moveTo(columx = 0, rowx = self.cursorY) #cursor back to the beginning of the line  # [+]

proc centerString*(self: var Lcd, strg: string) = #prints the string in the center of the display
  ## Write the string at the center of the display
  ##
  runnableExamples:
    self.centerString("Hello Nim")
  ##
  ## *Parameters**
  ## - *strg* = string to write in the display.
  let posCur = max(0, int(self.numColum div 2) - (len(strg) div 2))  # [~]
  self.moveTo(columx = uint8(posCur), rowx = self.cursorY)  # [~]
  self.putString(strg)

proc customChar*[T](self: var Lcd, location: uint8, charmap: array[0..7, T])= #macke custom char
  ## Create custom characters
  ## Watch the example file attached to this module.
  let charOk = makeArray(charmap)
  let location = location and 0x07
  self.lcdSendCommand(lcdCgRam or (location shl uint8(3)))
  sleepUs(40)
  for line in 0..7:
    self.lcdWriteData(charOk[line])
    sleepUs(40)
  self.moveTo(self.cursorX, self.cursorY)

proc displayOn*(self: Lcd) =
  ## Activate the display
  self.lcdSendCommand(lcdOnCtrl or lcdOnDisplay)

proc displayOff*(self: Lcd) =
  ## Deactivate the display
  self.lcdSendCommand(lcdOnCtrl)

proc showCursor*(self: Lcd) =
  ## Show the cursor on the display
  self.lcdSendCommand(lcdOnCtrl or lcdOnDisplay or lcdOnCursor)

proc hideCursor*(self: Lcd) =
  ## hides the cursor on the display
  self.lcdSendCommand(lcdOnCtrl or lcdOnDisplay)

proc blinkCursorOn*(self: Lcd) =
  ## Show the blink  cursor
  self.lcdSendCommand(lcdOnCtrl or lcdOnDisplay or lcdOnCursor or lcdOnBlink)

proc blinkCursorOff*(self: Lcd) =
  ## Show the non-blink cursor
  self.lcdSendCommand(lcdOnCtrl or lcdOnDisplay or lcdOnCursor)

proc backLightOn*(self: var Lcd) =  # [~]
  ## Turn on the displays backlighting LED
  self.backLight = true  # [~]
  self.lcdSendByte(1 shl lcdShiftBackLight)

proc backLightOff*(self: var Lcd) =  # [~]
  ## Turn off the displays backlighting LED
  self.backLight = false  # [~]
  self.lcdSendByte(0)  # [~]

proc clear*(self: var Lcd) =
  ## It cleans the whole display and place the cursor in 0.0
  self.lcdSendCommand(lcdClr)
  self.lcdSendCommand(lcdHome)
  self.cursorX = 0
  self.cursorY = 0

proc initDisplay*(i2c: ptr I2cInst, lcdAdd:uint8, numLines:uint8, numColum:uint8): Lcd =
  ## Display initiator
  ##
  runnableExamples:
    initDisplay(i2c=i2c1, lcdAdd=0x27, numLines=2, numColum=16)
  ## **Parameters:**
  ## - i2c = name of the block where the display connected (i2c0 or i2c1).
  ## - lcdAdd = hardware address of the display.
  ## - numLines = number of display lines
  ## - numColum = number of display rows.
  result = Lcd(i2c: i2c, lcdadd: lcdAdd, numLines: numlines, numColum: numColum)
  result.initDisplay()

when isMainModule:
  stdioInitAll()
  const sda = 2.Gpio
  const scl = 3.Gpio

  discard i2c1.init(100000)
  sda.setFunction(I2C); sda.pullUp()
  scl.setFunction(I2C); scl.pullUp()

  var lcd = initDisplay(i2c=i2c1, lcdAdd=0x27.uint8, numLines=4, numColum=20)
  let nim = [0x00,0x11,0x15,0x15,0x1f,0x1b,0x1f,0x00]
  lcd.customChar(0, nim)
  while true:
    lcd.clear()
    lcd.backLightOn()
    lcd.putChar(char(0))
    lcd.centerString("Test Lib")
    lcd.moveto(15,0)
    lcd.putChar(char(0))
    lcd.moveTo(0,1)
    lcd.centerString("Ver: " & disp1602Ver)
    sleepMs(1500)
    lcd.clear()
    lcd.shiftString("Ver: " & disp1602Ver, dir = true, cross = true, effect = 0)
    lcd.moveTo(0,1)
    lcd.shiftString("Ver: " & disp1602Ver, dir = false, cross = true, effect = 0)
    lcd.moveTo(0,0)
    lcd.shiftString("Ver: " & disp1602Ver, dir = false, cross = false, effect = 0)
    sleepMs(1500)
    lcd.clear()
    for r in 0'u8..3'u8:
      lcd.moveTo(0, r)
      lcd.putString("Riga " & $r)
      sleepMs(1000)
    lcd.moveTo(0, 3)
    lcd.centerString("centro")
    sleepMs(1500)
