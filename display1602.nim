#[
Driver for display type 1604 (HD44780+connected via PCF8574 on I2C) write in Nim.
This is a port of https://github.com/Seeed-Studio/Grove_LCD_RGB_Backlight
The MIT License (MIT)
Copyright (c) 2022 Martin Andrea (Martinix75)
testet with Nim 1.6.6
]#
#[ ===== LEGENDA MODIFICHE =====
   codice nuovo      # [+]   -> riga AGGIUNTA
   # [~] codice vecchio      -> riga MODIFICATA: versione vecchia (commentata)
   codice nuovo      # [~]   -> riga MODIFICATA: versione nuova (subito sotto la vecchia)
   # [-] codice vecchio      -> riga TOLTA (lasciata commentata)
   # >>> MOD n: perche'  ... # <<< MOD n   -> inizio/fine di ogni gruppo di modifiche
]#
## This module offers you methods to simply manage the SSD1602 display
## (HHD44780) via the I2C connection (with PCF8574 module).
# >>> MOD 1: toSeq e round non servono piu', serve repeat per lcdCross
# [-] from sequtils import toSeq
# [-] from math import round
from strutils import repeat  # [+]
# <<< MOD 1
#import picostdlib/[stdio, time]
import picostdlib
import picostdlib/hardware/[i2c, gpio]
import picostdlib/pico/[time, stdio]


const
  # >>> MOD 0: versione
  # [~] disp1602Ver* = "2.0.0" #not moor REF.
  disp1602Ver* = "2.0.1" #not moor REF.  # [~]
  # <<< MOD 0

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
# >>> MOD 2: stato globale eliminato -> la retroilluminazione diventa un campo di Lcd
#            (blen e lcdBackLight erano doppioni e condivisi tra piu' display;
#             impiledNewLine e fd non erano usati)
# [-] var
# [-]   lcdBackLight:uint8 = 0x01
# [-]   blen: uint8 = 1 #1 = lcd on 0=off
# [-]   impiledNewLine = 0
# [-]   fd: uint8
# <<< MOD 2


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
# [-] proc toString(self: Lcd, seqx: seq[char]): string   # MOD 9: non serve piu'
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
# >>> MOD 2: ora modificano lo stato dell'oggetto -> var
# [~] proc backLightOn*(self: Lcd)
proc backLightOn*(self: var Lcd)  # [~]
# [~] proc backLightOff*(self: Lcd)
proc backLightOff*(self: var Lcd)  # [~]
# <<< MOD 2
proc hideCursor*(self: Lcd)

#---------- private procedures ----------
proc lcdSendByte(self: Lcd, valore: uint8) =
  let addVal = valore.unsafeAddr
  let lenn = csize_t(1)#valore.len*seizeof(valore))
  # >>> MOD 3: nostop deve essere false, altrimenti non c'e' mai lo STOP e il bus I2C non viene rilasciato
  # [~] discard writeBlocking(self.i2c, self.lcdAdd.I2CAddress, addVal, lenn, true)
  discard writeBlocking(self.i2c, self.lcdAdd.I2CAddress, addVal, lenn, false)  # [~]
  # <<< MOD 3

proc lcdWriteWord(self: Lcd, command: uint8) =
  var temp = command
  # >>> MOD 2: usa lo stato dell'oggetto invece della globale blen
  # [~] if blen == 1:
  if self.backLight:  # [~]
  # <<< MOD 2
    temp = temp or 0x08
  else:
    temp = temp and 0xf7
  #print("WriteWord: " & $temp & '\n')
  self.lcdSendByte(temp)

# >>> MOD 4: nuova proc: invia un byte (comando o dato) come 2 nibble in UNA sola
#            transazione I2C (prima erano 4 transazioni separate: ~3 volte piu' lento)
proc lcdSendNibbles(self: Lcd, value: uint8, rs: bool) =  # [+]
  var base: uint8 = 0  # [+]
  if rs: base = base or lcdMaskRs  # [+]
  if self.backLight: base = base or uint8(1 shl lcdShiftBackLight)  # [+]
  let hi = base or (((value shr 4) and 0x0f) shl lcdShiftData)  # [+]
  let lo = base or ((value and 0x0f) shl lcdShiftData)  # [+]
  var buf = [hi or lcdMaskE, hi, lo or lcdMaskE, lo]  # [+]
  discard writeBlocking(self.i2c, self.lcdAdd.I2CAddress, buf[0].addr, csize_t(buf.len), false)  # [+]
# <<< MOD 4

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
  # >>> MOD 4: stessa sequenza di prima, ma in un'unica transazione (vedi lcdSendNibbles)
  # [-] var buf = ((lcdBackLight shl lcdShiftBackLight) or (((comm shr 0x04) and 0x0f) shl lcdShiftData))
  # [-] self.lcdWriteWord(buf or lcdMaskE)
  # [-] #print("Command1: " & $(buf or lcdMaskE) & '\n')
  # [-] self.lcdWriteWord(buf)
  # [-] #print("Command2: " & $buf & '\n')
  # [-] buf = ((lcdBackLight shl lcdShiftBackLight) or (( comm and 0x0f) shl lcdShiftData))
  # [-] self.lcdWriteWord(buf or lcdMaskE)
  # [-] #print("Command3: " & $(buf or lcdMaskE) & '\n')
  # [-] self.lcdWriteWord(buf)
  # [-] #print("Command4: " & $buf & '\n')
  self.lcdSendNibbles(comm, rs = false)  # [+]
  # <<< MOD 4
  if comm <= 3:
    sleepMs(5)

proc lcdWriteData(self: Lcd, data: uint8) =
  # >>> MOD 4: come sopra
  # [-] var buf = (lcdMaskRs or (lcdBackLight shl lcdShiftBackLight) or (((data shr 0x04) and 0x0f) shl lcdShiftData))
  # [-] self.lcdWriteWord(buf or lcdMaskE)
  # [-] self.lcdWriteWord(buf)
  # [-] buf = (lcdMaskRs or (lcdBackLight shl lcdShiftBackLight) or ((data and 0x0f) shl lcdShiftData))
  # [-] self.lcdWriteWord(buf or lcdMaskE)
  # [-] self.lcdWriteWord(buf)
  self.lcdSendNibbles(data, rs = true)  # [+]
  # <<< MOD 4

proc makeArray[T](charmap: array[0..7, T]): array[0..7, uint8] =
  for index in countup(0,7):
    result[index] = uint8(charmap[index])

proc lcdFormatStr(self: Lcd, strg: string, dir: bool): string = #controlla la lunghezza delal stringa
  # >>> MOD 9: chars.delete(len(strg)) era fuori indice (IndexDefect con Nim 2.x),
  #            e uint8(len) si tronca con stringhe > 255. Ora semplice slicing.
  # [-] var chars = toSeq(strg)
  # [-] var lenseq = uint8(len(chars))
  # [-] if lenseq > self.numColum:
  # [-]   while lenseq > self.numColum:
  # [-]     if dir == false:
  # [-]       chars.delete(len(strg))
  # [-]     else:
  # [-]       chars.delete(0)
  # [-]     lenseq = uint8(len(chars))
  # [-] result = self.toString(chars)
  let n = int(self.numColum)  # [+]
  if strg.len <= n:  # [+]
    result = strg  # [+]
  elif dir == false:  # [+]
    result = strg[0 ..< n]            # entra da sinistra: si tiene la testa  # [+]
  else:  # [+]
    result = strg[strg.len - n .. ^1] # entra da destra: si tiene la coda  # [+]
  # <<< MOD 9

# >>> MOD 9: non serve piu' (le string Nim si manipolano direttamente)
# [-] proc toString(self: Lcd, seqx: seq[char]): string = #convert seq in to string
# [-]   for j in seqx:
# [-]     result.add(j)
# <<< MOD 9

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
  # >>> MOD 10: con effect=1 e stringa >= numColum, (numColum-1)-lenstrg andava in underflow
  #             (uint8 -> 255): ~256 spazi aggiunti, animazione lunghissima.
  # [-] let lenstrg: uint8 = uint8(len(strg))
  # [~] var addSpace: uint8
  var addSpace = 0  # [~]
  if effect == 0:
    # [~] addSpace = self.numColum - 1
    addSpace = int(self.numColum)                    # la stringa esce del tutto  # [~]
  elif effect == 1:
    # [~] addSpace = (self.numColum - 1) - lenstrg
    addSpace = max(0, int(self.numColum) - strg.len) # si ferma sul bordo opposto  # [~]
  # [~] var buildString: string
  # [~] for _ in countup(uint8(0), addSpace):
  # [~]   buildString.add(' ')
  let buildString = repeat(' ', addSpace)  # [~]
  # <<< MOD 10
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
  # >>> MOD 5: Function Set completo (4 bit, numero righe). Mancava: il modo 2 righe
  #            dipendeva da cosa leggono i pin DB0-DB3 scollegati durante l'init.
  var funcSet: uint8 = lcdFunction  # [+]
  if self.numLines > 1:  # [+]
    funcSet = funcSet or lcdFunction2Lines  # [+]
  self.lcdSendCommand(funcSet)  # [+]
  # <<< MOD 5
  self.cursorX = 0
  self.cursorY = 0
  # >>> MOD 2: niente piu' globali
  # [-] impiledNewLine = 0
  # [~] lcdBackLight = 1
  self.backLight = true  # [~]
  # <<< MOD 2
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
  # >>> MOD 6: limiti di sicurezza (fuori range si scriveva in zone di DDRAM sbagliate)
  # [~] self.cursorX = columx
  self.cursorX = min(columx, self.numColum - 1)  # [~]
  # [~] self.cursorY = rowx
  self.cursorY = min(rowx, self.numLines - 1)  # [~]
  # <<< MOD 6
  var addrx = self.cursorX and 0x3f
  if (self.cursorY and 0x01) == uint8(1):
    addrx = addrx + 0x40
  # >>> MOD 6: (y and 0x02) vale 0 o 2, mai 1 -> le righe 2 e 3 finivano sulle righe 0 e 1
  # [~] if (self.cursorY and 0x02) == uint8(1):
  if (self.cursorY and 0x02) != 0:  # [~]
  # <<< MOD 6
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
  # >>> MOD 7: oltre l'ultima colonna il carattere viene scartato (prima sovrascriveva
  #            sempre l'ultima colonna). Niente moveTo dopo ogni carattere: l'HD44780
  #            incrementa l'indirizzo da solo (meta' del traffico I2C).
  if self.cursorX < self.numColum:  # [+]
    self.lcdWriteData(uint8(ord(charx)))  # (solo rientrata sotto l'if)
    self.cursorX = self.cursorX + 1       # (solo rientrata sotto l'if)
  # [-] if self.cursorX > self.numColum - 1:
  # [-]   self.cursorX = self.numColum - 1
  # [-] self.moveTo(columx = self.cursorX, rowx = self.cursorY)
  # <<< MOD 7

proc shiftChar*(self: var Lcd, charx: char, speed: uint16=400, dir=true) = #move the single character on the line
  ##  and move the single ASCII character on the display
  ##
  runnableExamples:
    self.moveTo(0,0)
    self.shiftChar('#', 300, true)
  ## **Parameters:**
  ## - *charx* = ascii char
  ## - *speed* = display crossing speed, dir =
  # >>> MOD 8: colonne fisse a 16 (17 passi: la colonna 16 su un 1604 e' il 1o carattere
  #            della riga 2/3) e con dir=false cursorX andava in underflow (0-1 = 255).
  # [-] if dir == true:
  # [-]   for _ in countup(0, 16):
  # [-]     self.lcdWriteData(uint8(ord(charx)))
  # [-]     sleepMs(speed)
  # [-]     self.moveTo(columx = self.cursorX, rowx = self.cursorY)
  # [-]     self.lcdWriteData(uint8(ord(' ')))
  # [-]     self.cursorX = self.cursorX + 1
  # [-]     self.moveTo(columx = self.cursorX, rowx = self.cursorY)
  # [-] else:
  # [-]   self.moveTo(columx = 16, rowx = self.cursorY)
  # [-]   for _ in countdown(16, 0):
  # [-]     self.lcdWriteData(uint8(ord(charx)))
  # [-]     sleepMs(speed)
  # [-]     self.moveTo(columx = self.cursorX, rowx = self.cursorY)
  # [-]     self.lcdWriteData(uint8(ord(' ')))
  # [-]     self.cursorX = self.cursorX - 1
  # [-]     self.moveTo(columx = self.cursorX, rowx = self.cursorY)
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
  # <<< MOD 8

proc putString*(self: var Lcd, strg: string) = #print the string on the display
  ## Write  string ASCII character from the position indicated with moveTo()
  ##
  runnableExamples:
    self.moveTo(7,0)
    self.putString("Hello Nim")
  ##
  ## **Parameters:**
  ## - *strg* = string to write in the display
  # >>> MOD 11: lunghezza in int (uint8(len) si tronca oltre 255 caratteri)
  # [-] let lenstrg = uint8(len(strg))
  # [~] if lenstrg <= self.numColum: # da mettere <= ;intest >
  if len(strg) <= int(self.numColum):  # [~]
  # <<< MOD 11
    for charx in strg:
      self.putChar(charx)
      #sleepMs(5)
  else:
    # [-] discard   # MOD 11: istruzione inutile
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
  # >>> MOD 12: scriveva numColum+1 spazi (il 17esimo cancellava il 1o carattere
  #             della riga 2/3 su un 1604) e faceva un moveTo per ogni carattere.
  # [-] var poscurX: uint8 = uint8(0)
  # [~] self.moveTo(columx = poscurX, rowx = self.cursorY) #moves the cursor to the beginning of the line
  self.moveTo(columx = 0, rowx = self.cursorY) #moves the cursor to the beginning of the line  # [~]
  # [~] for _ in uint8(0)..self.numColum: #repeat how many columxs there are
  for _ in 1 .. int(self.numColum):            #repeat how many columns there are  # [~]
    self.lcdWriteData(uint8(ord(' '))) #print "empty" character
    # [-] poscurX = poscurX + uint8(1)
    # [-] self.moveTo(columx = poscurX, rowx = self.cursorY) #moves the cursor one position
  self.moveTo(columx = 0, rowx = self.cursorY) #cursor back to the beginning of the line  # [+]
  # <<< MOD 12

proc centerString*(self: var Lcd, strg: string) = #prints the string in the center of the display
  ## Write the string at the center of the display
  ##
  runnableExamples:
    self.centerString("Hello Nim")
  ##
  ## *Parameters**
  ## - *strg* = string to write in the display.
  # >>> MOD 13: con stringhe piu' lunghe di numColum+1 posCur andava in underflow
  #             (uint8 -> ~250). float/round erano inutili (div e' gia' intera).
  # [-] let numColum = uint8(self.numColum div 2)
  # [-] let lenStr = uint8(len(strg))
  # [-] let division = float((lenStr div 2))
  # [-] let round = uint8(round(division))
  # [~] let posCur: uint8 = numColum - round
  let posCur = max(0, int(self.numColum div 2) - (len(strg) div 2))  # [~]
  # [~] self.moveTo(columx = posCur, rowx = self.cursorY)
  self.moveTo(columx = uint8(posCur), rowx = self.cursorY)  # [~]
  # <<< MOD 13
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

# >>> MOD 2: la retroilluminazione ora resta nello stato scelto
#            (prima ogni comando successivo la riaccendeva, e Off inviava 1 = bit RS)
# [~] proc backLightOn*(self: Lcd) =
proc backLightOn*(self: var Lcd) =  # [~]
  ## Turn on the displays backlighting LED
  # [~] lcdBackLight = 1
  self.backLight = true  # [~]
  self.lcdSendByte(1 shl lcdShiftBackLight)

# [~] proc backLightOff*(self: Lcd) =
proc backLightOff*(self: var Lcd) =  # [~]
  ## Turn off the displays backlighting LED
  # [~] #lcdBackLight = 0
  self.backLight = false  # [~]
  # [~] self.lcdSendByte(1)
  self.lcdSendByte(0)  # [~]
# <<< MOD 2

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
