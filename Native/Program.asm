; Derechos de autor © 2026 Personalizados López Venegas.
; SPDX-License-Identifier: GPL-2.0-only
INCLUDE Common.inc

EXTERN _wcsicmp:PROC, wcscmp:PROC, _stricmp:PROC, sprintf:PROC, free:PROC
EXTERN Say:PROC, ErrorLine:PROC, PrintPath:PROC, ToUtf8:PROC
EXTERN ParseUInt:PROC, ParseBccl:PROC, LookupField:PROC
EXTERN ProbeDevice:PROC, CapturePcScan:PROC, scanData:QWORD, scanSize:DWORD
EXTERN PrepareOutput:PROC, SaveScan:PROC, OpenResult:PROC

PUBLIC wmain

DpiIndex EQU 0
XIndex EQU 1
YIndex EQU 2
WidthIndex EQU 3
HeightIndex EQU 4
ColorIndex EQU 5
SkewIndex EQU 6
FormatIndex EQU 7
ScanFieldCount EQU 8
CommandIndex EQU 8
OutputIndex EQU 9
WaitIndex EQU 10
OpenIndex EQU 11
DryRunIndex EQU 12
OptionCount EQU 13
MaxSeconds EQU 2147483

.const
Wide optDpi, <--dpi>
Wide optX, <--x>
Wide optY, <--y>
Wide optWidth, <--ancho>
Wide optHeight, <--alto>
Wide optColor, <--color>
Wide optSkew, <--sesgo>
Wide optFormat, <--formato>
Wide optCommand, <--comando>
Wide optOutput, <--salida>
Wide optWait, <--espera>
Wide optOpen, <--abrir>
Wide optDryRun, <--solo-comando>
Wide optHelp, <--help>
Wide optAyuda, <--ayuda>
Wide optProbe, <--detectar>
ALIGN 8
optionNames DQ optDpi, optX, optY, optWidth, optHeight, optColor, optSkew, optFormat
            DQ optCommand, optOutput, optWait, optOpen, optDryRun
fieldNames DQ keyDpi, keyX, keyY, keyWidth, keyHeight, keyColor, keySkew, keyFormat
keyDpi DB 'RESOLUTION', 0
keyX DB 'OFFSET_X', 0
keyY DB 'OFFSET_Y', 0
keyWidth DB 'SIZE_X', 0
keyHeight DB 'SIZE_Y', 0
keyColor DB 'COLORPARAM', 0
keySkew DB 'SKEWCORRECTION', 0
keyFormat DB 'FORMAT', 0
keyFunction DB 'FUNCTION', 0
wordExecute DB 'EXECUTE', 0
wordPcScan DB 'PCSCAN', 0
valueJpeg DB 'JPEG', 0
valueRgb DB 'RGB', 0
valueOn DB 'ON', 0
valueOff DB 'OFF', 0
waitKey DB '--espera', 0
commandFormat DB '@BCCL EXECUTE FUNCTION=PCSCAN RESOLUTION=%u OFFSET_X=%u OFFSET_Y=%u '
              DB 'SIZE_X=%u SIZE_Y=%u COLORPARAM=%u SKEWCORRECTION=%s FORMAT=%s', 0
errUnknown DB 'Opción desconocida ', 0
errUnknownHint DB 'Usa --ayuda para ver las opciones.', 0
errDuplicate DB 'Opción repetida ', 0
errMissingValue DB 'Falta un valor para ', 0
errConflicting DB 'Usa --comando o las opciones del escaneo en cada ejecución.', 0
errCommand DB '--comando requiere @BCCL EXECUTE FUNCTION=PCSCAN.', 0
errField DB 'Campo PCSCAN desconocido %s.', 0
errNumber DB '%s debe ser un entero entre %u y %u.', 0
errSkew DB 'SKEWCORRECTION debe ser ON u OFF.', 0
errFormat DB 'FORMAT debe ser JPEG o RGB.', 0
errRgbSize DB 'El RGB solicitado excede el límite de lectura de 192 MiB.', 0
helpText DB 'ScanNCutPCScan 1.0.0', 13, 10
         DB 'Personalizados Lopez Venegas', 13, 10, 13, 10
         DB 'Captura por cable USB. Deja la máquina en Inicio y carga el tapete.', 13, 10, 13, 10
         DB '  ScanNCutPCScan.exe --dpi 100 --formato JPEG --salida tapete.jpg --abrir', 13, 10
         DB '  ScanNCutPCScan.exe --dpi 200 --formato RGB --y 514 --x 23 --ancho 2336 --alto 2353 --sesgo ON', 13, 10
         DB '  ScanNCutPCScan.exe --comando "@BCCL EXECUTE FUNCTION=PCSCAN RESOLUTION=100 FORMAT=JPEG"', 13, 10, 13, 10
         DB '  --dpi N                 Resolución solicitada. Predeterminado 100.', 13, 10
         DB '  --formato JPEG|RGB      JPEG por omisión. RGB guarda .rgb y genera una vista .png.', 13, 10
         DB '  --ancho N --alto N      Dimensiones en píxeles. Por omisión, 12 × dpi cada una.', 13, 10
         DB '  --x N --y N             Desplazamientos solicitados. Por omisión, 0 y 0.', 13, 10
         DB '  --color N --sesgo ON|OFF  COLORPARAM y SKEWCORRECTION. Por omisión, 1 y OFF.', 13, 10
         DB '  --salida RUTA           Nombre del archivo. Por omisión, nombre con fecha en la carpeta actual.', 13, 10
         DB '  --espera SEGUNDOS      Tiempo máximo de espera. Predeterminado 180.', 13, 10
         DB '  --abrir                 Abre el JPG o PNG resultante en el visor de Windows.', 13, 10
         DB '  --solo-comando          Muestra el comando sin abrir el dispositivo.', 13, 10
         DB '  --detectar              Consulta la conexión USB sin mover el tapete.', 0

.data
numericFields DD 100, 0, 0, 1200, 1200, 1
numericMinimums DD 1, 0, 0, 1, 1, 0
chosenSkew DQ valueOff
chosenFormat DQ valueJpeg

.data?
optionValues DQ OptionCount DUP (?)
rawFields DQ ScanFieldCount DUP (?)
commandFields DQ (MaxHeader / 2 + 2) DUP (?)
commandArgument DB (MaxHeader + 64) DUP (?)
commandText DB 256 DUP (?)
convertedValue DB 256 DUP (?)
errorBuffer DB (MaxHeader + 128) DUP (?)

.code
; RCX contiene una cadena UTF-16. EAX vale 1 si está vacía o solo tiene espacios en blanco.
IsBlank PROC
nextChar:
    movzx eax, WORD PTR [rcx]
    test eax, eax
    jz blank
    cmp eax, 20h
    ja hasText
    add rcx, 2
    jmp nextChar
blank:
    mov eax, 1
    ret
hasText:
    xor eax, eax
    ret
IsBlank ENDP

; ECX contiene argc y RDX contiene argv, incluido el ejecutable. Guarda los punteros UTF-16 de argv.
EnterFrame ReadOptions, 58h
    mov [rsp+30h], ecx
    mov [rsp+38h], rdx
    mov DWORD PTR [rsp+40h], 1    ; índice del argumento
nextArgument:
    mov eax, [rsp+40h]
    cmp eax, [rsp+30h]
    jae complete
    mov rdx, [rsp+38h]
    mov rax, [rdx+rax*8]
    mov [rsp+48h], rax            ; texto de la opción
    mov DWORD PTR [rsp+44h], 0    ; índice en la tabla de opciones
nextOption:
    mov eax, [rsp+44h]
    cmp eax, OptionCount
    jae unknown
    lea rdx, optionNames
    mov rdx, [rdx+rax*8]
    mov rcx, [rsp+48h]
    call _wcsicmp
    test eax, eax
    jz storeOption
    inc DWORD PTR [rsp+44h]
    jmp nextOption
storeOption:
    mov ecx, [rsp+44h]
    lea rdx, optionValues
    cmp QWORD PTR [rdx+rcx*8], 0
    jne repeated
    mov rax, [rsp+48h]
    cmp ecx, OpenIndex
    jae savePointer
    inc DWORD PTR [rsp+40h]
    mov eax, [rsp+40h]
    cmp eax, [rsp+30h]
    jae missing
    mov rdx, [rsp+38h]
    mov rcx, [rdx+rax*8]
    mov [rsp+50h], rcx
    cmp WORD PTR [rcx], '-'
    jne checkBlank
    cmp WORD PTR [rcx+2], '-'
    je missing
checkBlank:
    call IsBlank
    test eax, eax
    jnz missing
    mov rax, [rsp+50h]
savePointer:
    mov ecx, [rsp+44h]
    lea rdx, optionValues
    mov [rdx+rcx*8], rax
    inc DWORD PTR [rsp+40h]
    jmp nextArgument
unknown:
    lea rcx, errUnknown
    mov rdx, [rsp+48h]
    mov r8d, StdErr
    call PrintPath
    lea rcx, errUnknownHint
    call ErrorLine
    jmp done
repeated:
    lea rcx, errDuplicate
    jmp optionError
missing:
    lea rcx, errMissingValue
optionError:
    mov rdx, [rsp+48h]
    mov r8d, StdErr
    call PrintPath
    jmp done
complete:
    mov eax, 1
done:
LeaveFrame ReadOptions, 58h

; Interpreta el comando literal si se indicó. Rechaza funciones distintas de PCSCAN
; y campos que la herramienta no admite.
EnterFrame ReadRawCommand, 58h
    mov rcx, optionValues+CommandIndex*8
    test rcx, rcx
    jz complete
    lea rdx, optionValues
    xor eax, eax
checkConflict:
    cmp QWORD PTR [rdx+rax*8], 0
    jne conflict
    inc eax
    cmp eax, ScanFieldCount
    jb checkConflict
    lea rdx, commandArgument
    mov r8d, SIZEOF commandArgument
    call ToUtf8
    test eax, eax
    jz invalid
    lea rcx, commandArgument
    lea rdx, [rcx+rax-1]           ; fin del texto, excluido
trimStart:
    cmp rcx, rdx
    jae invalid
    cmp BYTE PTR [rcx], 20h
    ja trimEnd
    inc rcx
    jmp trimStart
trimEnd:
    cmp rdx, rcx
    jbe invalid
    cmp BYTE PTR [rdx-1], 20h
    ja parse
    dec rdx
    jmp trimEnd
parse:
    sub rdx, rcx
    lea r8, commandFields
    call ParseBccl
    test rax, rax
    jz invalid
    mov rcx, rax
    lea rdx, wordExecute
    call _stricmp
    test eax, eax
    jnz invalid
    lea rcx, commandFields
    lea rdx, keyFunction
    call LookupField
    test rax, rax
    jz invalid
    mov rcx, rax
    lea rdx, wordPcScan
    call _stricmp
    test eax, eax
    jnz invalid
    lea rax, commandFields
    mov [rsp+30h], rax
nextField:
    mov rax, [rsp+30h]
    mov rcx, [rax]
    test rcx, rcx
    jz complete
    lea rdx, keyFunction
    call _stricmp
    test eax, eax
    jz advance
    mov DWORD PTR [rsp+38h], 0
findField:
    mov eax, [rsp+38h]
    cmp eax, ScanFieldCount
    jae unknownField
    lea rdx, fieldNames
    mov rdx, [rdx+rax*8]
    mov rcx, [rsp+30h]
    mov rcx, [rcx]
    call _stricmp
    test eax, eax
    jz found
    inc DWORD PTR [rsp+38h]
    jmp findField
found:
    mov edx, [rsp+38h]
    mov rax, [rsp+30h]
    mov rax, [rax+8]
    lea rcx, rawFields
    mov [rcx+rdx*8], rax
advance:
    add QWORD PTR [rsp+30h], 16
    jmp nextField
unknownField:
    mov r8, [rsp+30h]
    mov r8, [r8]
    lea rcx, errorBuffer
    lea rdx, errField
    call sprintf
    lea rcx, errorBuffer
    call ErrorLine
    jmp done
conflict:
    lea rcx, errConflicting
    call ErrorLine
    jmp done
invalid:
    lea rcx, errCommand
    call ErrorLine
    jmp done
complete:
    mov eax, 1
done:
LeaveFrame ReadRawCommand, 58h

; ECX contiene el índice de la opción. RAX apunta a su valor UTF-8 o es nulo si se omitió.
EnterFrame ReadValue, 38h
    lea rdx, optionValues
    mov rax, [rdx+rcx*8]
    test rax, rax
    jnz convertValue
    cmp ecx, ScanFieldCount
    jae done
    lea rdx, rawFields
    mov rax, [rdx+rcx*8]
    jmp done
convertValue:
    mov rcx, rax
    lea rdx, convertedValue
    mov r8d, SIZEOF convertedValue
    call ToUtf8
    test eax, eax
    jnz converted
    mov BYTE PTR convertedValue, 0
converted:
    lea rax, convertedValue
done:
LeaveFrame ReadValue, 38h

EnterFrame ResolveScanOptions, 58h
    mov DWORD PTR [rsp+30h], 0    ; índice del campo numérico
nextNumber:
    mov ecx, [rsp+30h]
    call ReadValue
    test rax, rax
    jz next
    mov rcx, rax
    mov edx, 2147483647
    call ParseUInt
    mov edx, [rsp+30h]
    lea rcx, numericMinimums
    cmp eax, [rcx+rdx*4]
    jl badNumber
    lea rcx, numericFields
    mov [rcx+rdx*4], eax
next:
    cmp DWORD PTR [rsp+30h], DpiIndex
    jne advance
    mov eax, DWORD PTR numericFields
    imul rax, rax, 12
    mov edx, 2147483647
    cmp rax, rdx
    cmova rax, rdx
    mov DWORD PTR numericFields+WidthIndex*4, eax
    mov DWORD PTR numericFields+HeightIndex*4, eax
advance:
    inc DWORD PTR [rsp+30h]
    cmp DWORD PTR [rsp+30h], SkewIndex
    jb nextNumber
    mov ecx, SkewIndex
    call ReadValue
    test rax, rax
    jz readFormat
    mov [rsp+38h], rax
    mov rcx, rax
    lea rdx, valueOn
    call _stricmp
    test eax, eax
    jz enableSkew
    mov rcx, [rsp+38h]
    lea rdx, valueOff
    call _stricmp
    test eax, eax
    jz readFormat
    lea rcx, errSkew
    call ErrorLine
    jmp done
enableSkew:
    lea rax, valueOn
    mov chosenSkew, rax
readFormat:
    mov ecx, FormatIndex
    call ReadValue
    test rax, rax
    jz complete
    mov [rsp+38h], rax
    mov rcx, rax
    lea rdx, valueJpeg
    call _stricmp
    test eax, eax
    jz complete
    mov rcx, [rsp+38h]
    lea rdx, valueRgb
    call _stricmp
    test eax, eax
    jnz badFormat
    mov eax, DWORD PTR numericFields+WidthIndex*4
    mov edx, DWORD PTR numericFields+HeightIndex*4
    imul rax, rdx
    cmp rax, MaxScanBytes / 3
    ja oversized
    lea rax, valueRgb
    mov chosenFormat, rax
complete:
    mov eax, 1
    jmp done
badNumber:
    lea r8, fieldNames
    mov r8, [r8+rdx*8]
    mov r9d, [rcx+rdx*4]
    lea rcx, errorBuffer
    lea rdx, errNumber
    mov QWORD PTR [rsp+20h], 2147483647
    call sprintf
    lea rcx, errorBuffer
    call ErrorLine
    jmp done
badFormat:
    lea rcx, errFormat
    call ErrorLine
    jmp done
oversized:
    lea rcx, errRgbSize
    call ErrorLine
done:
LeaveFrame ResolveScanOptions, 58h

EnterFrame MakeCommand, 58h
    lea rcx, commandText
    lea rdx, commandFormat
    mov r8d, DWORD PTR numericFields+DpiIndex*4
    mov r9d, DWORD PTR numericFields+XIndex*4
    mov eax, DWORD PTR numericFields+YIndex*4
    mov [rsp+20h], rax
    mov eax, DWORD PTR numericFields+WidthIndex*4
    mov [rsp+28h], rax
    mov eax, DWORD PTR numericFields+HeightIndex*4
    mov [rsp+30h], rax
    mov eax, DWORD PTR numericFields+ColorIndex*4
    mov [rsp+38h], rax
    mov rax, chosenSkew
    mov [rsp+40h], rax
    mov rax, chosenFormat
    mov [rsp+48h], rax
    call sprintf
LeaveFrame MakeCommand, 58h

; EAX devuelve el tiempo de espera en milisegundos o cero si la opción es inválida.
EnterFrame TimeoutOption, 38h
    mov ecx, WaitIndex
    call ReadValue
    test rax, rax
    jz defaultTimeout
    mov rcx, rax
    mov edx, MaxSeconds
    call ParseUInt
    cmp eax, 1
    jl invalid
    imul eax, eax, 1000
    jmp done
defaultTimeout:
    mov eax, 180000
    jmp done
invalid:
    lea rcx, errorBuffer
    lea rdx, errNumber
    lea r8, waitKey
    mov r9d, 1
    mov QWORD PTR [rsp+20h], MaxSeconds
    call sprintf
    lea rcx, errorBuffer
    call ErrorLine
done:
LeaveFrame TimeoutOption, 38h

EnterFrame wmain, 58h
    mov [rsp+30h], ecx
    mov [rsp+38h], rdx
    cmp ecx, 1
    jbe help
    cmp ecx, 2
    jne options
    mov rcx, [rdx+8]
    lea rdx, optHelp
    call wcscmp
    test eax, eax
    jz help
    mov rcx, [rsp+38h]
    mov rcx, [rcx+8]
    lea rdx, optAyuda
    call wcscmp
    test eax, eax
    jz help
    mov rcx, [rsp+38h]
    mov rcx, [rcx+8]
    lea rdx, optProbe
    call wcscmp
    test eax, eax
    jnz options
    call ProbeDevice
    test eax, eax
    jnz success
    jmp failed
help:
    lea rcx, helpText
    call Say
    jmp success
options:
    mov ecx, [rsp+30h]
    mov rdx, [rsp+38h]
    call ReadOptions
    test eax, eax
    jz failed
    call ReadRawCommand
    test eax, eax
    jz failed
    call ResolveScanOptions
    test eax, eax
    jz failed
    call MakeCommand
    lea rcx, commandText
    call Say
    cmp QWORD PTR optionValues+DryRunIndex*8, 0
    jne success
    lea rax, valueRgb
    xor r8d, r8d
    cmp rax, chosenFormat
    sete r8b
    mov rcx, optionValues+OutputIndex*8
    mov edx, DWORD PTR numericFields+DpiIndex*4
    call PrepareOutput
    test eax, eax
    jz failed
    call TimeoutOption
    test eax, eax
    jz failed
    mov edx, eax
    lea rcx, commandText
    call CapturePcScan
    test eax, eax
    jz failed
    mov rcx, scanData
    mov edx, scanSize
    mov r8d, DWORD PTR numericFields+WidthIndex*4
    mov r9d, DWORD PTR numericFields+DpiIndex*4
    call SaveScan
    mov [rsp+40h], eax
    mov rcx, scanData
    call free
    cmp DWORD PTR [rsp+40h], 0
    je failed
    cmp QWORD PTR optionValues+OpenIndex*8, 0
    je success
    call OpenResult
    test eax, eax
    jz failed
success:
    xor eax, eax
    jmp done
failed:
    mov eax, 1
done:
LeaveFrame wmain, 58h

END
